/// 自有公网服务（非校内地址），按普通常量明文存放，不做 hex 编码。
library;

/// 自有服务的接口根路径。
const String kApiBase = 'https://app.duohuo.org.cn/api/v1';

/// 贡献者名单接口。
const String kContributorsEndpoint = '$kApiBase/contributors';

/// 公告接口。
const String kAnnouncementEndpoint = '$kApiBase/announcement';

/// 课表 WakeUp 分享口令生成接口。
const String kTimetableWakeupEndpoint = '$kApiBase/timetable/wakeup-share';

/// 课表 WakeUp 分享口令导入解析接口。
const String kTimetableWakeupImportEndpoint =
    '$kApiBase/timetable/wakeup-import';

/// 应用更新缓存接口，不由客户端直接访问 GitHub。
const String kUpdateEndpoint = '$kApiBase/updates';

/// 日程 AI 解析服务（第三方，非学校系统）。
///
/// 由 SmartCalendar 移植，仅发送用户输入的日程文本、当前时间与本机最近日程
/// 的标题/起止时间，不携带门户凭据、Cookie 或学号。
const String kCalendarAiEndpoint = 'https://rili.itbaike.cn/api.php';

// 该服务要求的 Bearer 令牌；hex 编码只为避免仓库出现明文密钥，
// 拿到源码或 APK 的人都能还原，按公开值对待。
const String _calendarAiTokenHex =
    '69747375706572676f646a69757368697368756169';

/// 日程 AI 解析服务使用的 Bearer 令牌。
final String kCalendarAiToken = String.fromCharCodes([
  for (var i = 0; i < _calendarAiTokenHex.length; i += 2)
    int.parse(_calendarAiTokenHex.substring(i, i + 2), radix: 16),
]);
