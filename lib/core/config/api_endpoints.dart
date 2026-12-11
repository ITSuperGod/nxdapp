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

// 第三方服务要求的 Bearer 令牌；hex 编码只为避免仓库出现明文密钥，
// 拿到源码或 APK 的人都能还原，按公开值对待。
const String _thirdPartyTokenHex = '69747375706572676f646a69757368697368756169';

/// 第三方服务使用的 Bearer 令牌。
final String kThirdPartyToken = String.fromCharCodes([
  for (var i = 0; i < _thirdPartyTokenHex.length; i += 2)
    int.parse(_thirdPartyTokenHex.substring(i, i + 2), radix: 16),
]);
