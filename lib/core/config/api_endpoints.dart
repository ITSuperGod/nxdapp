/// 公网第三方服务地址，按普通常量明文存放，不做 hex 编码。
library;

/// 日程 AI 解析服务（第三方，非学校系统）。
///
/// 由 SmartCalendar 移植，仅发送用户输入的日程文本、当前时间与本机最近日程
/// 的标题/起止时间，不携带门户凭据、Cookie 或学号。
const String kCalendarAiEndpoint = 'https://rili.itbaike.cn/api.php';

/// WakeUp 课表分享口令解析服务（第三方，非学校系统）。
///
/// 只发送 32 位分享口令，不携带门户凭据、Cookie 或学号。
const String kWakeupImportEndpoint = 'https://rili.itbaike.cn/wakeup.php';

/// 天气代理（第三方，非学校系统）。
///
/// 只发送播报设置里用户填写的城市名，由服务端转发给天气源；不携带门户凭据、
/// Cookie 或学号。
const String kWeatherEndpoint = 'https://rili.itbaike.cn/weather.php';

/// 今日推荐音乐的直链解析服务（第三方，非学校系统）。
///
/// 只发送用户填写的歌名或歌手名，服务端返回一首可免费播放的曲目直链；
/// 不携带门户凭据、Cookie 或学号。
const String kMusicEndpoint = 'https://rili.itbaike.cn/music.php';

/// 在线音色合成代理（第三方，非学校系统）。
///
/// 只有用户在「设置 → 播报」里显式选择「在线音色」时才会请求：把整段播报文稿
/// （含课程名、考试与待办）发给服务端合成语音，服务端再转发给微软语音服务。
const String kTtsEndpoint = 'https://rili.itbaike.cn/tts.php';

/// 「吃什么」食堂服务的基址（第三方，非学校系统）。
///
/// 原生小程序「吃什么」的公开 API 与上传图片都在这个基址下：接口为
/// [kCanteenApiEndpoint]，图片地址为基址拼接服务端返回的相对路径。只发送
/// 用户主动提交的食堂信息、评分与评论，不携带门户凭据、Cookie 或学号。
const String kCanteenEndpoint = 'https://rili.itbaike.cn/canteen/';

/// 「吃什么」食堂公开 API 地址（第三方，非学校系统）。
const String kCanteenApiEndpoint = '${kCanteenEndpoint}api.php';

/// GitHub 公开 Release 列表查询（第三方，非学校系统）。
///
/// 应用内更新读取这个公开仓库的 Release 列表，挑选比当前版本新的最高可用
/// 版本（可跳过多个中间版本）并汇总更新说明；只访问版本号、更新说明与安装包
/// 大小/地址，不携带门户凭据、Cookie、学号、应用版本或任何个人数据。安装包
/// 下载走多个镜像，见 `lib/core/update/update_source.dart`。
const String kAppReleaseEndpoint =
    'https://api.github.com/repos/ITSuperGod/nxdapp/releases?per_page=100';

// 第三方服务要求的 Bearer 令牌；hex 编码只为避免仓库出现明文密钥，
// 拿到源码或 APK 的人都能还原，按公开值对待。
const String _thirdPartyTokenHex = '69747375706572676f646a69757368697368756169';

/// 第三方服务使用的 Bearer 令牌。
final String kThirdPartyToken = String.fromCharCodes([
  for (var i = 0; i < _thirdPartyTokenHex.length; i += 2)
    int.parse(_thirdPartyTokenHex.substring(i, i + 2), radix: 16),
]);
