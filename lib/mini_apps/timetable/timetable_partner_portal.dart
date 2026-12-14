import '../../core/auth/portal_exceptions.dart';
import '../../core/auth/portal_http.dart';
import '../../core/auth/portal_session.dart';
import '../../core/logging/app_log.dart';
import 'timetable_api.dart';
import 'timetable_exam_parser.dart';
import 'timetable_import_models.dart';
import 'timetable_models.dart';
import 'timetable_schedule_event.dart';

/// 一次拉取到的 TA 的课表。
class PartnerPortalSnapshot {
  const PartnerPortalSnapshot({
    required this.termCode,
    required this.snapshot,
    required this.exams,
    this.examDetails = const {},
  });

  final String termCode;
  final TimetableSnapshot snapshot;
  final List<ScheduleEvent> exams;

  /// 考试展示元信息（`examKey -> ExamDisplayMeta`），与 [exams] 一起写入考试安排页。
  final Map<String, ExamDisplayMeta> examDetails;

  int get courseCount => snapshot.courses.length;

  int get slotCount =>
      snapshot.courses.fold(0, (sum, course) => sum + course.slots.length);

  /// 转成与口令导入相同的结果类型，复用同一套落盘逻辑。
  WakeupImportResult toImportResult({String? name}) => WakeupImportResult(
    defaultName: name ?? 'TA的课表',
    snapshot: snapshot,
    courseCount: courseCount,
    slotCount: slotCount,
    exams: exams,
    examDetails: examDetails,
  );
}

/// 情侣课表的主路径：用 TA 自己的门户账号直接拉课表。
///
/// 只读写 [PortalSession.partner] 的独立会话，不碰本机自己的登录态；口令导入
/// 仍然保留为备选，两者最终都落到同一张「情侣课表」里。
class TimetablePartnerPortal {
  TimetablePartnerPortal._();
  static final _log = AppLog.logger('timetable.partner_portal');

  /// 打开绑定在情侣会话上的登录客户端，Cookie 会写进 TA 的独立存储。
  static Future<PortalHttp> createLoginClient() =>
      PortalSession.partner.createLoginClient();

  /// 拉当前学期的课表与考试。
  ///
  /// 网络、凭据、登录态问题都原样抛出 [PortalException] 的子类，由界面按类型
  /// 提示；考试拉取失败不影响课表本身，只记一条日志。
  static Future<PartnerPortalSnapshot> fetchCurrentSnapshot({
    DateTime? now,
  }) async {
    final executor = PortalSession.partner.executor;
    final termCode = await TimetableApi.fetchCurrentTermCode(
      executor: executor,
    );
    final snapshot = await TimetableApi.fetchTermSnapshot(
      termCode,
      executor: executor,
      now: now,
    );
    var exams = <ScheduleEvent>[];
    var examDetails = <String, ExamDisplayMeta>{};
    try {
      final fetched = await TimetableApi.fetchExamsWithMeta(
        termCode,
        executor: executor,
      );
      exams = fetched.exams;
      examDetails = fetched.details;
    } catch (error, stackTrace) {
      // 考试是附加信息：拉不到就只显示课表，别让整个同步失败。
      _log.warning(
        'exams.failed',
        fields: {
          'service': 'jwxt',
          'stage': 'partner.exams',
          if (error is PortalException) 'code': error.code,
        },
        error: error,
        stackTrace: stackTrace,
      );
    }
    return PartnerPortalSnapshot(
      termCode: termCode,
      snapshot: snapshot,
      exams: exams,
      examDetails: examDetails,
    );
  }

  /// 清掉 TA 的登录态与凭据；解绑情侣课表时调用。
  static Future<void> signOut() async {
    await PortalSession.partner.clear();
  }
}
