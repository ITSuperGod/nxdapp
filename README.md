<p align="center">
  <img src="assets/images/app_icon.png" alt="星历 Logo" width="160" />
</p>

# 星历

面向南京信息工程大学学生的校园服务 App：把日程、课表、成绩、空教室、公告栏、图书馆、宿舍电费等常用功能放在同一个入口里，绑定一次统一门户之后即可直接使用。

> 非官方项目，由个人开发与维护，与学校及任何下属部门无关。

[![Flutter CI](https://github.com/ITSuperGod/nxdapp/actions/workflows/ci.yml/badge.svg)](https://github.com/ITSuperGod/nxdapp/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/ITSuperGod/nxdapp)](https://github.com/ITSuperGod/nxdapp/releases/latest)

## 功能

### 日程与课程表

- 日历首页：日程、待办、每天自动同步与手动同步，同步产生的变化用 `new` 标记
- 支持自然语言录入（AI 解析）、语音输入与本地检索
- 课表实时同步教务，考试安排自动进课表，支持备注、配色、调课、单双周
- 支持粘贴 WakeUp 分享口令导入课表，也支持 4×6、4×2、2×2 等 Android 桌面小组件
- 今日播报：一键朗读今日天气、课程与考试、待办，可调语速与音色（含在线音色），播完自动推荐并播放一首歌

### 学习与成绩

- 查看当前学期、周次与学期进度，查询 GPA、已修学分、平均绩点、班级与专业排名
- 查看各学期成绩明细、双创学分与劳动积分
- 图书馆馆藏检索（在馆状态）与「我的借阅」查询

### 校园生活

- 按教学楼、日期、时段与楼层查找空教室
- 按时段、楼层和教室类型筛选结果
- 查看宿舍电费余额和历史用量，按校区、楼栋选择宿舍
- 信息公告栏：按关键词、类目订阅学校公告，可预览 PDF、图片与 Office 附件

### 通用能力

- 统一门户登录使用学校自己的登录页，应用不接触也不保存明文密码
- 支持深色模式、自定义应用图标、状态栏沉浸、折叠屏与平板双栏布局
- 支持应用内检查更新与手动导入课表

## 下载与安装

前往 [Releases](https://github.com/ITSuperGod/nxdapp/releases/latest) 下载最新 APK，安装后也可以在应用内检查更新。

- 需要 Android 8.0 及以上（`minSdk 26`），目前只提供 `arm64-v8a` 版本
- 未上架应用商店，GitHub Releases 是主要分发渠道
- 首次安装时，Android 可能要求允许安装来自未知来源的应用

## 登录与隐私

需要登录的数据都由学校统一门户与学校自己的页面完成，应用不会代收或上传密码。

- 学号、门户会话 Cookie 只保存在系统安全存储（Android Keystore / iOS Keychain）里；项目没有云端账号，也不向任何服务器发送门户凭据或 Cookie
- 首次启动会询问是否同意隐私政策；不同意时课表同步、导入等功能不可用，可随时在「我的 → 设置 → 隐私」修改，详见 [隐私说明](PRIVACY.md)
- 除学校业务系统外，应用只连接日历 AI 解析服务（仅发送用户输入、当前时间与本地日程的标题/起止时间，不携带门户凭据、Cookie 或学号）
- 诊断日志只在设备本地缓存并自动脱敏，不会自动上传；可随时在「我的 → 设置 → 导出诊断日志」导出或清除

## 问题与反馈

遇到问题请先确认应用版本、机型、系统版本和复现步骤，也可以在「我的 → 设置 → 导出诊断日志」导出日志后提 Issue。提交时注意不要包含学号、Cookie、地址等敏感截图。

欢迎参与共建，熟悉 Flutter 或 H5 都可以：

- [贡献指南](CONTRIBUTING.md)：开发环境、运行测试、提交规范与发布流程
- [架构说明](docs/architecture.md)：分层、路由、依赖与返回、状态管理、日志与 VPN
- [开发一个小程序](docs/mini-app-guide.md)：原生 Flutter 与 H5 接入步骤
- [统一门户登录](docs/portal-auth.md)：CAS 认证链路、会话复用、异常处理与安全边界
- [校园地址与密钥](docs/configuration.md)：校内地址的 hex 编码约定与 Android 网络配置
- [日志与诊断](docs/logging.md)：日志写入、自动裁剪、脱敏与本地导出
- [路线图](docs/roadmap.md)：计划中的功能和待办事项

## 免责声明

- 本项目是学生自发开发的非官方工具，与南京信息工程大学及其任何下属部门无关
- 数据来自学校各业务系统，仅供学习交流，请勿用于商业用途
- 学校系统可能随时调整，项目不保证接口持续可用
- 使用本软件产生的任何后果由使用者自行承担

## License

> [!IMPORTANT]
> 采用 [AGPL-3.0](LICENSE) 协议
