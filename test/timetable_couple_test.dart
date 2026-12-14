import 'package:flutter_test/flutter_test.dart';
import 'package:xingli/mini_apps/timetable/timetable_couple.dart';
import 'package:xingli/mini_apps/timetable/timetable_models.dart';
import 'package:xingli/mini_apps/timetable/timetable_multi_models.dart';

CourseSlot _slot({int day = 1, int start = 1, int end = 2}) => CourseSlot(
  day: day,
  startNode: start,
  endNode: end,
  weeks: '1111111111111111',
);

Course _course(String name) => Course(
  id: 'c_$name',
  name: name,
  slots: [_slot()],
  source: CourseSource.jwxt,
);

GridCell _cell({int day = 1, int start = 1, int end = 2, bool active = true}) =>
    GridCell(
      course: _course('高等数学'),
      slot: _slot(day: day, start: start, end: end),
      conflictCount: 0,
      activeThisWeek: active,
    );

CoupleBlock _block({
  int day = 1,
  int start = 1,
  int end = 2,
  bool shared = false,
}) => CoupleBlock(
  courseName: '大学物理',
  location: '',
  day: day,
  startNode: start,
  endNode: end,
  startUnit: (start - 1).toDouble(),
  endUnit: end.toDouble(),
  shared: shared,
);

ScheduleMetadata _meta(String id) => ScheduleMetadata(
  id: id,
  name: 'TA的课表',
  sourceKind: TimetableSourceKind.wakeupImport,
  termCode: '2026-2027-1',
);

void main() {
  group('情侣课表索引', () {
    test('情侣字段能完整往返', () {
      final index = SchedulesIndex(
        schedules: [_meta('wakeup_1')],
        coupleScheduleId: 'wakeup_1',
        coupleOverlayEnabled: false,
        coupleAlignByDate: false,
      );
      final restored = SchedulesIndex.fromJson(index.toJson());
      expect(restored.coupleScheduleId, 'wakeup_1');
      expect(restored.coupleOverlayEnabled, isFalse);
      expect(restored.coupleAlignByDate, isFalse);
    });

    test('默认值不写盘，读回仍是显示 + 按日期对齐', () {
      final json = SchedulesIndex(schedules: [_meta('wakeup_1')]).toJson();
      expect(json.containsKey('coupleScheduleId'), isFalse);
      expect(json.containsKey('coupleOverlayEnabled'), isFalse);
      expect(json.containsKey('coupleAlignByDate'), isFalse);
      final restored = SchedulesIndex.fromJson(json);
      expect(restored.coupleScheduleId, isEmpty);
      expect(restored.coupleOverlayEnabled, isTrue);
      expect(restored.coupleAlignByDate, isTrue);
    });

    test('已删除的课表 id 按未连接处理', () {
      final restored = SchedulesIndex.fromJson({
        'schedules': [_meta('wakeup_1').toJson()],
        'coupleScheduleId': 'wakeup_gone',
      });
      expect(restored.coupleScheduleId, isEmpty);
    });

    test('解除只清 id，不动显示与对齐偏好', () {
      const index = SchedulesIndex(
        coupleScheduleId: 'wakeup_1',
        coupleOverlayEnabled: false,
      );
      final cleared = index.copyWith(clearCouple: true);
      expect(cleared.coupleScheduleId, isEmpty);
      expect(cleared.coupleOverlayEnabled, isFalse);
    });
  });

  group('撞课判定', () {
    test('同一格重合并命中', () {
      expect(coupleOverlapsMine(_cell(), _block()), isTrue);
    });

    test('部分重叠也算撞课', () {
      expect(
        coupleOverlapsMine(_cell(start: 1, end: 2), _block(start: 2, end: 3)),
        isTrue,
      );
    });

    test('相邻但不重叠不算', () {
      expect(
        coupleOverlapsMine(_cell(start: 1, end: 2), _block(start: 3, end: 4)),
        isFalse,
      );
    });

    test('不同天不算', () {
      expect(coupleOverlapsMine(_cell(day: 1), _block(day: 2)), isFalse);
    });

    test('本周不上的格子不算', () {
      expect(coupleOverlapsMine(_cell(active: false), _block()), isFalse);
    });
  });
}
