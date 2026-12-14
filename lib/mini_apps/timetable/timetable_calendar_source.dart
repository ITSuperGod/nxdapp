import 'package:flutter/foundation.dart';

import '../../core/schedule/calendar_source.dart';
import 'timetable_controller.dart';
import 'timetable_couple.dart';
import 'timetable_exam_merge.dart';
import 'timetable_models.dart';
import 'timetable_overrides.dart';
import 'timetable_schedule_event.dart';
import 'timetable_timing.dart';

/// 课表小程序提供给日程页的实现。
///
/// 只读取 [TimetableController] 的公开数据，不写课表存储；课程变化（同步、
/// 调课、改色）通过控制器自身的 [ChangeNotifier] 通知日程页。
class TimetableCalendarSource implements CalendarSchoolSource {
  TimetableCalendarSource([TimetableController? controller])
    : _controller = controller ?? TimetableController.instance;

  final TimetableController _controller;

  @override
  Listenable get changes => _controller;

  @override
  Future<void> ensureReady() async {
    await _controller.ensureStarted();
    await _controller.refreshCouplePartnerStatus();
    await _controller.ensureCoupleLoaded();
  }

  @override
  List<CalendarCourseOccurrence> coursesOn(DateTime date) {
    final day = calendarDay(date);
    final items = <CalendarCourseOccurrence>[];
    final mine = <String>{};
    for (final item in _controller.coursesOnDate(day)) {
      final time = _controller.timeForSlot(item.course, item.slot, date: day);
      final title = courseDisplayName(course: item.course, slot: item.slot);
      mine.add('${time.start ?? ''}|${time.end ?? ''}|$title');
      items.add(
        CalendarCourseOccurrence(
          id:
              'course:${item.course.id}:${calendarDayKey(day)}:'
              '${item.slot.startNode}-${item.slot.endNode}',
          title: title,
          date: day,
          start: time.start ?? '',
          end: time.end ?? '',
          location: item.slot.location,
          teacher: item.slot.teacher,
          color: item.slot.color ?? item.course.colorIndex,
        ),
      );
    }
    final couple = _controller.coupleOverlayController;
    if (couple != null) {
      for (final (course, slot) in coupleItemsOnDate(
        _controller,
        couple,
        day,
      )) {
        final time = couple.timeForSlot(course, slot, date: day);
        final title = courseDisplayName(course: course, slot: slot);
        // 一起上的课已经出现在自己的课表里，不要再重复一条。
        if (mine.contains('${time.start ?? ''}|${time.end ?? ''}|$title')) {
          continue;
        }
        items.add(
          CalendarCourseOccurrence(
            id:
                'partner:${course.id}:${calendarDayKey(day)}:'
                '${slot.startNode}-${slot.endNode}',
            title: title,
            date: day,
            start: time.start ?? '',
            end: time.end ?? '',
            location: slot.location,
            teacher: slot.teacher,
            color: slot.color ?? course.colorIndex,
            isPartner: true,
          ),
        );
      }
    }
    return items;
  }

  /// 当前可见的 TA 日程：叠加开关关闭时为空；与主课表同场考试不重复展示。
  List<ScheduleEvent> _visiblePartnerEvents() {
    final couple = _controller.coupleOverlayController;
    if (couple == null) return const [];
    final primaryExams = [
      for (final e in _controller.scheduleEvents)
        if (e.isExam) e,
    ];
    return [
      for (final e in couple.scheduleEvents)
        if (!e.isExam || !primaryExams.any((p) => isSameExam(p, e))) e,
    ];
  }

  @override
  List<CalendarScheduleItem> scheduleItemsOn(DateTime date) {
    final day = calendarDay(date);
    final items = <CalendarScheduleItem>[];
    for (final event in _controller.scheduleEvents) {
      if (!_sameDay(event.date, day)) continue;
      items.add(
        CalendarScheduleItem(
          id: 'event:${event.id}',
          title: event.title,
          date: day,
          start: event.start.format(),
          end: event.end.format(),
          isExam: event.isExam,
          location: event.location,
          note: event.note,
        ),
      );
    }
    for (final event in _visiblePartnerEvents()) {
      if (!_sameDay(event.date, day)) continue;
      items.add(
        CalendarScheduleItem(
          id: 'partner_event:${event.id}',
          title: event.title,
          date: day,
          start: event.start.format(),
          end: event.end.format(),
          isExam: event.isExam,
          location: event.location,
          note: event.note,
          isPartner: true,
        ),
      );
    }
    return items;
  }

  @override
  Map<String, String> contentFingerprints() {
    final result = <String, String>{};
    for (final course in _controller.courses) {
      if (course.hidden) continue;
      for (var index = 0; index < course.slots.length; index++) {
        final slot = course.slots[index];
        final weeks = weeksOf(slot);
        if (weeks.isEmpty) continue;
        final time = _controller.effectiveSlotTime(
          slot.startNode,
          slot.endNode,
          kind: timingKindOf(course: course, slot: slot),
        );
        final title = courseDisplayName(course: course, slot: slot);
        for (final week in weeks) {
          final monday = _controller.weekStartDate(week);
          final date = monday.add(Duration(days: slot.day - 1));
          result['course:${course.id}:$index:$week'] =
              '${calendarDayKey(date)}|${time.start ?? ''}|'
              '${time.end ?? ''}|$title|${slot.location}';
        }
      }
    }
    for (final event in _controller.scheduleEvents) {
      result['schedule:${event.id}'] =
          '${calendarDayKey(event.date)}|${event.start.format()}|'
          '${event.end.format()}|${event.title}|${event.location}|'
          '${event.kind.name}';
    }
    for (final event in _visiblePartnerEvents()) {
      result['partner_schedule:${event.id}'] =
          '${calendarDayKey(event.date)}|${event.start.format()}|'
          '${event.end.format()}|${event.title}|${event.location}|'
          '${event.kind.name}';
    }
    return result;
  }

  @override
  Future<CalendarSyncOutcome> sync() async {
    await ensureReady();
    if (!_controller.portalBound) {
      return const CalendarSyncOutcome(ok: false, message: '未绑定统一门户，无法更新课表与考试');
    }
    final before = contentFingerprints();
    final started = await _controller.manualSync();
    final ok =
        started &&
        _controller.lastSyncOutcome?.success == true &&
        _controller.syncStatus == TimetableSyncStatus.success;
    final after = contentFingerprints();
    final changed = <DateTime>{};
    if (ok) {
      for (final key in {...before.keys, ...after.keys}) {
        final old = before[key];
        final now = after[key];
        if (old == now) continue;
        for (final raw in [old, now]) {
          if (raw == null) continue;
          final day = calendarParseDay(raw.split('|').first);
          if (day != null) changed.add(day);
        }
      }
    }
    return CalendarSyncOutcome(
      ok: ok,
      changedDates: changed,
      message: ok ? null : '更新失败，请稍后重试',
    );
  }

  @override
  DateTime? get lastSyncSuccessAt => _controller.lastSyncSuccessAt;

  @override
  bool get portalBound => _controller.portalBound;

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}
