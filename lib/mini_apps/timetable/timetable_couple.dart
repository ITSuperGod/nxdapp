/// 情侣课表的纯计算部分：把 TA 的课投影成周视图叠加块、判定撞课、算共同空闲。
///
/// 这里只读两个 [TimetableController] 的公开数据，不写存储；周视图与首页日历共用
/// 同一套判定，避免两处对「一起上课」的理解不一致。
library;

import 'timetable_controller.dart';
import 'timetable_models.dart';

/// TA 的课在周视图里的一块；[startUnit]/[endUnit] 以节为单位（第 n 节是 [n-1, n]）。
class CoupleBlock {
  const CoupleBlock({
    required this.courseName,
    required this.location,
    required this.day,
    required this.startNode,
    required this.endNode,
    required this.startUnit,
    required this.endUnit,
    required this.shared,
  });

  final String courseName;
  final String location;

  /// 1 = 周一 … 7 = 周日。
  final int day;
  final int startNode;
  final int endNode;
  final double startUnit;
  final double endUnit;

  /// 我也在这节课上（同名 + 同起止节）。
  final bool shared;
}

/// 共同空闲的一段：第 [startNode] 节首到第 [endNode] 节尾。
class CoupleFreeWindow {
  const CoupleFreeWindow({
    required this.day,
    required this.startNode,
    required this.endNode,
    required this.start,
    required this.end,
  });

  final int day;
  final int startNode;
  final int endNode;

  /// 'HH:mm'。
  final String start;
  final String end;
}

/// TA 的课按周投影。
///
/// [alignByDate] 为 true 时按日期取课（两边开学日不同也能对齐），否则按周次编号取课。
/// 只保留 [week] 这一周真的要上的课。
List<CoupleBlock> coupleBlocksForWeek(
  TimetableController mine,
  TimetableController partner,
  int week, {
  bool alignByDate = true,
}) {
  final mineCells = <int, List<GridCell>>{
    for (var day = 1; day <= 7; day++) day: mine.cellsForDay(week, day),
  };
  final blocks = <CoupleBlock>[];
  for (var day = 1; day <= 7; day++) {
    final items = alignByDate
        ? _partnerItemsOnDate(mine, partner, week, day)
        : [
            for (final cell in partner.cellsForDay(week, day))
              if (cell.activeThisWeek) (cell.course, cell.slot),
          ];
    for (final (course, slot) in items) {
      if (slot.day != day) continue;
      final startUnit = (slot.startNode - 1).toDouble();
      final endUnit = slot.endNode.toDouble();
      if (endUnit <= startUnit) continue;
      blocks.add(
        CoupleBlock(
          courseName: courseDisplayName(course: course, slot: slot),
          location: slot.location,
          day: day,
          startNode: slot.startNode,
          endNode: slot.endNode,
          startUnit: startUnit,
          endUnit: endUnit,
          shared: mineCells[day]!.any(
            (cell) =>
                cell.activeThisWeek &&
                cell.slot.startNode == slot.startNode &&
                cell.slot.endNode == slot.endNode &&
                courseDisplayName(
                      course: cell.course,
                      slot: cell.slot,
                    ).trim() ==
                    courseDisplayName(course: course, slot: slot).trim(),
          ),
        ),
      );
    }
  }
  blocks.sort((a, b) {
    final byDay = a.day.compareTo(b.day);
    return byDay != 0 ? byDay : a.startUnit.compareTo(b.startUnit);
  });
  return blocks;
}

/// TA 与我撞在同一时间段（不必同名）的块；周视图用来画「TA 也在这」角标。
bool coupleOverlapsMine(GridCell mine, CoupleBlock block) =>
    mine.activeThisWeek &&
    mine.slot.day == block.day &&
    mine.slot.startNode <= block.endNode &&
    block.startNode <= mine.slot.endNode;

/// 本周共同空闲（只算周一到周五、连续至少 [minNodes] 节）。
///
/// [nodes] 是当天节次数；缺省读我的课表设置。
List<CoupleFreeWindow> coupleFreeWindows(
  TimetableController mine,
  TimetableController partner,
  int week, {
  bool alignByDate = true,
  int? nodes,
  int minNodes = 2,
  int maxWindows = 6,
}) {
  final lastNode = nodes ?? mine.settings.nodesPerDay.clamp(1, 12);
  final windows = <CoupleFreeWindow>[];
  for (var day = 1; day <= 5; day++) {
    final busy = <int>{};
    for (final cell in mine.cellsForDay(week, day)) {
      if (!cell.activeThisWeek) continue;
      for (var n = cell.slot.startNode; n <= cell.slot.endNode; n++) {
        busy.add(n);
      }
    }
    final partnerItems = alignByDate
        ? _partnerItemsOnDate(mine, partner, week, day)
        : [
            for (final cell in partner.cellsForDay(week, day))
              if (cell.activeThisWeek) (cell.course, cell.slot),
          ];
    for (final (_, slot) in partnerItems) {
      if (slot.day != day) continue;
      for (var n = slot.startNode; n <= slot.endNode; n++) {
        busy.add(n);
      }
    }
    var runStart = 0;
    for (var n = 1; n <= lastNode + 1; n++) {
      final free = n <= lastNode && !busy.contains(n);
      if (free && runStart == 0) runStart = n;
      if (!free && runStart != 0) {
        final runEnd = n - 1;
        final startPeriod = mine.periodAt(runStart);
        final endPeriod = mine.periodAt(runEnd);
        if (runEnd - runStart + 1 >= minNodes &&
            startPeriod != null &&
            endPeriod != null) {
          windows.add(
            CoupleFreeWindow(
              day: day,
              startNode: runStart,
              endNode: runEnd,
              start: startPeriod.start,
              end: endPeriod.end,
            ),
          );
        }
        runStart = 0;
      }
    }
  }
  if (windows.length > maxWindows) {
    return windows.sublist(0, maxWindows);
  }
  return windows;
}

/// 按日期取 TA 的课；TA 还没设开学日时退回按周次编号取课，避免整周空白。
List<(Course, CourseSlot)> _partnerItemsOnDate(
  TimetableController mine,
  TimetableController partner,
  int week,
  int day,
) {
  final date = mine.dateOfColumn(week, day);
  return coupleItemsOnDate(mine, partner, date);
}

/// 某一天 TA 的课（首页日历用）：与周视图共用同一套对齐规则。
List<(Course, CourseSlot)> coupleItemsOnDate(
  TimetableController mine,
  TimetableController partner,
  DateTime date,
) {
  final day = DateTime(date.year, date.month, date.day);
  if (partner.settings.termStartDate != null) {
    return [
      for (final item in partner.coursesOnDate(day, allowPendingWeek: true))
        (item.course, item.slot),
    ];
  }
  final week = mine.actualWeek(day);
  if (week == null) return const [];
  return [
    for (final cell in partner.cellsForDay(week, day.weekday))
      if (cell.activeThisWeek) (cell.course, cell.slot),
  ];
}
