import '../../core/academic/course_credits.dart';
import 'score_controller.dart';

/// 以成绩查询中的及格记录作为培养计划等模块的已获学分课程源。
class ScoreCourseCreditSource implements CourseCreditSource {
  const ScoreCourseCreditSource([this._controller]);

  final ScoreController? _controller;

  ScoreController get _target => _controller ?? ScoreController.instance;

  @override
  Future<List<EarnedCourse>?> loadEarnedCourses({bool refresh = false}) async {
    final controller = _target;
    if (refresh) {
      await controller.refresh();
    } else {
      await controller.ensureStarted();
    }
    final report = controller.report;
    if (report == null || !controller.portalBound) return null;
    return [
      for (final record in report.records)
        if (record.passed)
          EarnedCourse(code: record.courseCode, name: record.courseName),
    ];
  }
}
