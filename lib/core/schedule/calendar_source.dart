/// 日程页读取课表与考试数据的跨小程序接口。
///
/// 小程序之间不能互相 import：课表小程序实现 [CalendarSchoolSource]，由壳在启动时
/// 登记到 [CalendarSchool.source]；日程页只通过这里读取，不依赖课表的内部实现。
library;

import 'package:flutter/foundation.dart';

/// 只保留年月日，用作按天聚合的 key。
DateTime calendarDay(DateTime value) =>
    DateTime(value.year, value.month, value.day);

/// 'yyyy-MM-dd'，用于持久化和比较。
String calendarDayKey(DateTime value) {
  final day = calendarDay(value);
  final month = day.month.toString().padLeft(2, '0');
  final date = day.day.toString().padLeft(2, '0');
  return '${day.year}-$month-$date';
}

/// 把 'yyyy-MM-dd' 解析成当地零点；非法返回 null。
DateTime? calendarParseDay(String raw) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw.trim());
  if (match == null) return null;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  return DateTime(year, month, day);
}

/// 某天的一节课，已套用周次、调课与单日修改。
@immutable
class CalendarCourseOccurrence {
  const CalendarCourseOccurrence({
    required this.id,
    required this.title,
    required this.date,
    required this.start,
    required this.end,
    this.location = '',
    this.teacher = '',
    this.color,
    this.isPartner = false,
  });

  /// 稳定标识：课程 id + 日期 + 节次，重复构建不会导致列表跳动。
  final String id;
  final String title;
  final DateTime date;

  /// 'HH:mm'；教务没有时刻表时为空串（按全天处理）。
  final String start;
  final String end;
  final String location;
  final String teacher;

  /// 用户自选色号；null 表示使用默认色。
  final int? color;

  /// 是否来自情侣课表（TA 的课）；日程页用不同颜色和标签区分。
  final bool isPartner;
}

/// 某天的考试或其他教务日程（不含课程）。
@immutable
class CalendarScheduleItem {
  const CalendarScheduleItem({
    required this.id,
    required this.title,
    required this.date,
    required this.start,
    required this.end,
    required this.isExam,
    this.location = '',
    this.note = '',
    this.isPartner = false,
  });

  final String id;
  final String title;
  final DateTime date;
  final String start;
  final String end;

  /// true = 考试；false = 「其他」日程。
  final bool isExam;
  final String location;
  final String note;

  /// 是否来自情侣课表（TA 的考试或其他日程）；日程页用不同标签和配色区分。
  final bool isPartner;
}

/// 一次同步的结果。
@immutable
class CalendarSyncOutcome {
  const CalendarSyncOutcome({
    required this.ok,
    this.changedDates = const <DateTime>{},
    this.message,
  });

  /// 是否真正完成了远程同步；未绑定门户、断网或正在同步时为 false。
  final bool ok;

  /// 本次同步内容有变化的日期（当地零点）。
  final Set<DateTime> changedDates;
  final String? message;
}

/// 日程页依赖的课表能力（课表小程序实现）。
abstract interface class CalendarSchoolSource {
  /// 课表数据变化（同步、切周、调课、改色等）时通知。
  Listenable get changes;

  /// 读本地缓存并完成初始化；重复调用应当幂等。
  Future<void> ensureReady();

  /// 指定日期的课程。
  List<CalendarCourseOccurrence> coursesOn(DateTime date);

  /// 指定日期的考试与其他日程。
  List<CalendarScheduleItem> scheduleItemsOn(DateTime date);

  /// 全部课程与考试的日期级内容指纹。
  ///
  /// key 是稳定条目 id，value 形如 `yyyy-MM-dd|开始|结束|标题|地点`。
  /// 同步前后各取一次即可算出哪些日期发生了变化，不需要逐天做投影。
  Map<String, String> contentFingerprints();

  /// 触发一次教务同步；不受节流限制。未绑定门户时返回 ok = false。
  Future<CalendarSyncOutcome> sync();

  /// 最近一次**成功**同步的时间；从未成功为 null。
  ///
  /// 日程页据此判断课表自身（登录、冷启动、课表页）完成的同步是否需要补算
  /// 变化标记，避免重复发请求。
  DateTime? get lastSyncSuccessAt;

  /// 是否已绑定统一门户（未绑定时不发起同步）。
  bool get portalBound;
}

/// 全局登记点。未登记（例如 widget 测试）时为 null，调用方应按「没有课表」处理。
abstract final class CalendarSchool {
  static CalendarSchoolSource? source;
}
