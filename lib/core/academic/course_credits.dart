import 'package:flutter/foundation.dart';

/// 已获得学分的课程标识，供培养计划等模块与成绩记录匹配，不暴露考试分数。
@immutable
class EarnedCourse {
  const EarnedCourse({required this.code, required this.name});

  /// 教务课程号（`KCH` / `XSKCH`）。
  final String code;

  /// 课程名称，仅在课程号缺失时用于匹配。
  final String name;
}

/// 提供当前账号已获学分课程的跨小程序接口。
///
/// 成绩查询小程序实现该接口并在应用启动时登记到 [CourseCredits.source]；
/// 培养计划只通过这里读取，不直接依赖成绩小程序的内部实现。
abstract interface class CourseCreditSource {
  /// 读取已获学分课程；[refresh] 为 true 时要求刷新成绩。
  ///
  /// 成绩数据不可用时返回 null，由调用方保持中性状态。
  Future<List<EarnedCourse>?> loadEarnedCourses({bool refresh = false});
}

/// 全局登记点。未登记（例如独立 widget 测试）时为 null。
abstract final class CourseCredits {
  static CourseCreditSource? source;
}
