# 统一门户登录

学校各业务系统（教务、一卡通、信息门户、双创、劳动、图书馆）都挂在统一的 CAS 门户后面。`lib/core/auth/` 负责用本机保存的学号密码在纯网络层完成登录，并把会话共享给所有小程序。

## 模块分层

| 组件 | 文件 | 职责 |
|---|---|---|
| `PortalSession` | `portal_session.dart` | 全局单例门面，对外提供 `request()`、`clientFor()`、`ensureLoggedIn()`、`executor`、`verifyCredential()` 等方法 |
| `SessionExecutor` | `session_executor.dart` | 会话调度核心，负责单飞刷新（并发只登一次）、修订号去重、多域主机锁，以及非幂等首跳不盲目重放 |
| `ServiceAuthSpec` | `service_auth_spec.dart` | 声明式业务鉴权契约（`JwxtAppSpec`、`IportalSpec`、`IcardSpec`、`LibrarySpec`、`InnovationSpec`、`LaborSpec`），描述各子系统如何建会话和判定失效 |
| `CasSession` / `CampusTransport` | `cas_session.dart`、`campus_transport.dart` | 串行与 CAS 交互取 ST，挂载 VPN 准备拦截器（`VpnPreparationInterceptor`）、AIA 补证书拦截器（`AiaTrustInterceptor`）与 `PortalCookieManager` |
| `NuistLogin` | `nuist_login.dart` | 一次完整的 CAS 学号密码登录：打开登录页、取验证码、加密密码、提交表单、跟随 302 |

一般业务代码直接调 `PortalSession` 即可。

## 凭据

绑定后，学号密码以 `PortalCredentials`（`portal_credentials.dart`）存在 `flutter_secure_storage`（Android Keystore / iOS Keychain）中，键名为 `nuist_portal_credentials`：

| 字段 | 含义 |
|---|---|
| `studentId` | 学号（门户用户名），校验为 6–20 位数字 |
| `password` | 门户登录密码 |
| `savedAt` | 最后一次成功登录或重新验证的时间 |

保存的 JSON 带 `schemaVersion`（当前为 `1`）。`PortalCredentialStore` 在内存里缓存最近一次读取结果，冷启动时多个模块几乎同时询问绑定状态只会解密一次；`save` / `delete` 后递增代次，避免迟到的读取覆盖新缓存。升级时若发现旧的 `nuist_portal_passkey` 键，会顺手删除，避免旧版私钥继续留在设备上。

明文密码只在本机内存里短暂存在，落盘由系统安全存储加密；`toString()`、日志与异常都不包含密码。

## 登录流程

学校 CAS 对任何非空学号都要求图形验证码，所以一次登录至少包含「打开登录页 → 取验证码 → 提交」三步：

1. `NuistLogin.open(service)` 请求 `/authserver/login`，跟随跳转。若 CAS 票根仍有效，服务端会直接把请求送到目标服务，此时无需账号密码；否则解析登录页里的 `execution` 与 `pwdEncryptSalt`。
2. `checkNeedCaptcha()` 询问 `/authserver/checkNeedCaptcha.htl?username=<学号>`。接口异常或返回结构无法识别时按「需要验证码」处理。
3. `fetchCaptcha()` 从 `/authserver/getCaptcha.htl` 取一张 JPEG 验证码，图片与当前 Cookie 会话绑定，必须和 `submit()` 使用同一个客户端。
4. `submit(captcha: ...)` 按门户 `encrypt.js` 的规则加密密码后以 `application/x-www-form-urlencoded` 提交；验证码错误时服务端返回 401 并重渲染登录页，`submit()` 会把失败页里的新 `execution` 和新盐刷新到对象上，再抛 `PortalCaptchaError`。

密码加密规则（必须与 `encrypt.js` 逐字一致）：`randomString(64) + 密码`，AES-128-CBC/PKCS7，key 为 `pwdEncryptSalt` 的 UTF-8 字节，iv 为 16 个随机字符，最后 Base64。随机字符集为 `ABCDEFGHJKMNPQRSTWXYZabcdefhijkmnprstwxyz2345678`；盐缺失或长度不是 16 字节时退回明文，与服务端脚本的降级行为一致。

CAS 用字符串精确匹配 `service`，编码形式变了可能导致 ticket 验证失败，所以 `loginUrlFor` 复刻 Python 的 `quote(service, safe=':/')`。

### 会话失效后的自动重登

`CasSession.authenticateResult()` 在登录期间串行占用队列：先清掉旧 `CASTGC`（`forceFreshLogin` 时），读取本机凭据，再走一次上面的流程。CAS 要求验证码时，`CasSession` 通过 `PortalCaptchaGate` 请求壳层弹出验证码对话框：

- 弹窗等待用户输入的时间不计入 40 秒网络超时；取图、提交等网络步骤仍受超时保护。
- 用户填错验证码最多重试 `maxCaptchaAttempts = 3` 次，超出后抛 `captcha_attempts_exceeded`。
- 用户取消输入（返回 `null`）时登录以 `captcha_cancelled` 结束，可在下次请求重试。
- 没有壳层（纯单测、命令行脚本）时 `PortalCaptchaGate.handler` 为空，直接返回 `null`，不会悄悄失败。

绑定页（`portal_bind_page.dart`）用 `CasSession.createBindingClient()` 拿独立内存 CookieJar，先让用户输入学号密码并取一次验证码；验证通过后才由 `PortalBindingActions.bind` 保存凭据、清理旧会话并通知各模块。验证失败时原有登录状态不受影响。

## PortalSession 接口

全局单例 `PortalSession.instance`，所有小程序共用：

| 成员 | 说明 |
|---|---|
| `request(service, send)` | 最常用：带会话发请求，响应被拦回登录页时自动强制重登并重放一次 |
| `executor` | 暴露 `SessionExecutor`，配合 `ServiceAuthSpec` 做声明式会话管理 |
| `ensureLoggedIn(service, {force, trustRestored, onStage})` | 确保服务已登录并返回落地 URL（`force: true` 无视缓存重登；`trustRestored: false` 不采信磁盘恢复缓存） |
| `ensureLoggedInWithEvidence(...)` | 同上，额外返回诊断日志引用 |
| `clientFor(service, {force})` | 确保登录后返回带会话 Cookie 的客户端 |
| `syncToWebView(urls)` | 把会话 Cookie 灌进 WebView（H5 小程序用） |
| `clear({includeWebView})` | 清空会话（不清进行中的 `_pending`） |
| `verifyCredential({service, onStage})` | 先清缓存再强制重登，用于「测试登录」检验保存的学号密码是否仍然有效 |
| `credentialError` | `ValueNotifier<PortalCredentialError?>`，UI 监听它显示「已失效」 |
| `debugCookieNames(url)` | 仅调试用，只返回 Cookie 名和域，不返回值 |

两点注意：

- `request()` 的 `send` 回调在会话失效时可能执行两次，不要在回调里放有副作用的逻辑。
- 「测试登录」要调 `verifyCredential` 而不是普通登录，因为票根还有效时普通登录会走 SSO 快路径、不会真正提交账号密码，测不出凭据是否已被修改或锁定。

## 会话复用与边界处理

- Cookie 用 `PersistCookieJar` 存在系统安全存储里，必须同时开 `persistSession: true` 和 `ignoreExpires: true`（`CASTGC` 和 `JSESSIONID` 都没有 `expires`）。
- 门户和 VPN 共用自定义的 `PortalCookieManager`。默认的 `dio_cookie_manager` 会把重定向响应的 Cookie 存到 `Location` 目标上，容易引发偶发无限重定向；另外个别学校系统（如劳动教育）在 HTTPS 下返回 `SameSite=None` 却漏了 `Secure`，标准解析会抛错丢掉整批 Cookie。`PortalCookieManager` 改为每跳按响应来源保存，并剥离非法的 `SameSite` 属性做单条容错。
- `service → 落地 URL` 表经 `EstablishedStore` 落到同一安全存储（例如一卡通落地 URL 带 JWT），信任期 12 小时，冷启动可直接复用。
- 第一个服务完成账号密码登录拿到 `CASTGC` 后，切其他服务直接走服务端 SSO 放行，不用再提交一次凭据。同一服务的并发请求合流到同一个 `Future`，不同服务的登录排在全局单队列里串行执行，单次失败不会卡死队列。

## 异常分类

`PortalException` 是 `sealed class`，业务层务必按类型区分：

| 类型 | 含义 | UI 处理 |
|---|---|---|
| `PortalNetworkError` | 超时、断网、证书校验失败，不能推断凭据失效 | 提示重试 |
| `PortalCredentialError` | 学号或密码被修改、账号被锁定、未绑定或解析失败 | 引导重新绑定 |
| `PortalCaptchaError` | 图形验证码错误；`CasSession` 内部重试，业务层一般不直接看到 | 重新取图并输入 |
| `PortalLoginError` | 响应结构异常、登录页缺少表单、service 不匹配、重登后仍跳回登录页、验证码多次失败或取消 | 提示稍后再试 |

避免将网络故障误报为凭据失效，否则会误导用户进行不必要的重新绑定。

## 服务白名单

`PortalServices` 定义了 6 个服务常量：教务 `jwxt`、一卡通 `icard`、信息门户 `iportal`、双创平台 `cxcyjy`、劳动教育 `labor`、图书馆 `library`。

CAS 按字符串精确匹配 `service`，差一个字符就会登录后跳回 `/authserver/login`：主机名统一从 `CampusHosts` 派生，路径、大小写和尾斜杠保持服务端原样（注意 `CampusHosts.labor` 需保持首字母大写 `Labor.<根域>`）。

## 安全边界

- 学号密码只存系统安全存储，出网只发给学校 CAS 登录页；不提供给任何其他服务。
- 门户会话 Cookie 与凭据一样存在 `FlutterSecureStorage`，不写明文文件。
- 绑定与登录只访问学校域名（外加补证书链所需的 CA Issuers）。社团自有服务（应用公告、应用更新、贡献者名单、课表分享、校园地图）和小公交服务都不带门户凭据或会话。
- 验证码图片只在本机内存里渲染给用户，不落盘、不进日志。
- 诊断日志在 debug 和 release 构建中均本地脱敏留存，不自动上传，URL 认证参数、Cookie、ticket、JWT、密码、验证码上下文由统一脱敏器遮蔽，见 [日志与诊断](logging.md)。

## 已知缺口

- 不计划移植 webvpn 模式，校外访问统一由内置 Rust VPN 承担（见 [架构说明 § 校园 VPN](architecture.md#校园-vpn)）。
- 无法自动识别所有失败文案：`classifyFailure` 按关键词把错误分成验证码、账号密码与其他登录错误三类，未覆盖的提示会落到通用 `PortalLoginError`。
- `PortalSession`、`NuistLogin`、`PortalCookieManager`、`PortalCredentialStore`、门户绑定与多模块鉴权恢复均已有单元测试。
