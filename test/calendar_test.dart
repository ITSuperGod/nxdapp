import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xingli/core/app_directories.dart';
import 'package:xingli/core/logging/app_log.dart';
import 'package:xingli/core/schedule/calendar_source.dart';
import 'package:xingli/core/schedule/external_calendar_todos.dart';
import 'package:xingli/mini_apps/calendar/calendar_ai.dart';
import 'package:xingli/mini_apps/calendar/calendar_controller.dart';
import 'package:xingli/mini_apps/calendar/calendar_models.dart';
import 'package:xingli/mini_apps/calendar/calendar_store.dart';

/// 可编程的课表数据源，替换真实课表小程序。
class _FakeSource implements CalendarSchoolSource {
  final _changes = ChangeNotifier();

  Map<String, String> fingerprints = const {};
  DateTime? successAt;
  CalendarSyncOutcome outcome = const CalendarSyncOutcome(ok: true);
  int syncCalls = 0;
  Completer<void>? syncGate;
  Map<String, List<CalendarScheduleItem>> scheduleItems = {};

  @override
  Listenable get changes => _changes;

  @override
  Future<void> ensureReady() async {}

  @override
  List<CalendarCourseOccurrence> coursesOn(DateTime date) => const [];

  @override
  List<CalendarScheduleItem> scheduleItemsOn(DateTime date) =>
      scheduleItems[calendarDayKey(date)] ?? const [];

  void notifyChanged() => _changes.notifyListeners();

  @override
  Map<String, String> contentFingerprints() => Map.of(fingerprints);

  @override
  Future<CalendarSyncOutcome> sync() async {
    syncCalls++;
    final gate = syncGate;
    if (gate != null) await gate.future;
    return outcome;
  }

  @override
  DateTime? get lastSyncSuccessAt => successAt;

  @override
  bool portalBound = true;

  void dispose() => _changes.dispose();
}

CalendarEvent _event({
  String id = 'event-1',
  String title = '小组会议',
  required DateTime start,
  required DateTime end,
}) => CalendarEvent(
  id: id,
  title: title,
  start: start,
  end: end,
  createdAt: start,
  updatedAt: start,
);

/// 直接返回固定响应的 Dio 适配器，让 AI 解析测试不发真实请求。
class _AiAdapter implements HttpClientAdapter {
  _AiAdapter(this.respond);

  final ResponseBody Function() respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => respond();

  @override
  void close({bool force = false}) {}
}

CalendarAiClient _ai(ResponseBody Function() respond) =>
    CalendarAiClient(dio: Dio()..httpClientAdapter = _AiAdapter(respond));

ResponseBody _jsonBody(Object body, {int status = 200}) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );

Future<void> _deleteTempDirectory(Directory directory) async {
  for (var attempt = 0; ; attempt++) {
    try {
      if (await directory.exists()) await directory.delete(recursive: true);
      return;
    } on FileSystemException {
      if (attempt >= 5) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late _FakeSource source;
  late CalendarController controller;

  final now = DateTime(2026, 12, 11, 9, 30);

  setUp(() async {
    await AppLog.resetForTesting();
    root = await Directory.systemTemp.createTemp('calendar_test_');
    AppDirectories.overrideForTesting(applicationDocuments: () async => root);
    source = _FakeSource();
    CalendarSchool.source = source;
    controller = CalendarController.forTesting(clock: () => now);
  });

  tearDown(() async {
    controller.dispose();
    source.dispose();
    CalendarSchool.source = null;
    AppDirectories.resetForTesting();
    await AppLog.resetForTesting();
    await _deleteTempDirectory(root);
  });

  group('日历考试标注', () {
    CalendarScheduleItem item({
      required String id,
      required DateTime date,
      required bool isExam,
    }) => CalendarScheduleItem(
      id: id,
      title: isExam ? '高等数学' : '学术讲座',
      date: date,
      start: '09:00',
      end: '11:00',
      isExam: isExam,
    );

    test('有考试的日期标记为考试日，普通教务日程不算', () async {
      final examDay = DateTime(2026, 12, 15);
      final otherDay = DateTime(2026, 12, 16);
      source.scheduleItems = {
        calendarDayKey(examDay): [
          item(id: 'exam-1', date: examDay, isExam: true),
        ],
        calendarDayKey(otherDay): [
          item(id: 'other-1', date: otherDay, isExam: false),
        ],
      };
      await controller.ensureStarted();

      expect(controller.hasExam(examDay), isTrue);
      expect(controller.hasExam(otherDay), isFalse);
      expect(controller.hasExam(DateTime(2026, 12, 17)), isFalse);
      expect(controller.countFor(examDay), 1);
    });

    test('课表数据变化后考试标记与条数一起刷新', () async {
      final examDay = DateTime(2026, 12, 15);
      await controller.ensureStarted();
      expect(controller.hasExam(examDay), isFalse);

      source.scheduleItems = {
        calendarDayKey(examDay): [
          item(id: 'exam-1', date: examDay, isExam: true),
        ],
      };
      source.notifyChanged();
      await Future<void>.delayed(const Duration(milliseconds: 300));

      expect(controller.hasExam(examDay), isTrue);
      expect(controller.countFor(examDay), 1);

      source.scheduleItems = {};
      source.notifyChanged();
      await Future<void>.delayed(const Duration(milliseconds: 300));

      expect(controller.hasExam(examDay), isFalse);
      expect(controller.countFor(examDay), 0);
    });
  });

  group('日程模型', () {
    test('跨天日程与自然日相交，边界按左闭右开处理', () {
      final event = _event(
        start: DateTime(2026, 12, 11, 22),
        end: DateTime(2026, 12, 12, 2),
      );
      expect(event.overlapsDay(DateTime(2026, 12, 11)), isTrue);
      expect(event.overlapsDay(DateTime(2026, 12, 12)), isTrue);
      expect(event.overlapsDay(DateTime(2026, 12, 10)), isFalse);
      expect(event.overlapsDay(DateTime(2026, 12, 13)), isFalse);
    });

    test('坏 JSON 条目被拒绝，缺省字段按已确认、全天处理', () {
      expect(
        CalendarEvent.tryFromJson({
          'id': 'e1',
          'title': '讲座',
          'start': '2026-12-11T10:00:00.000',
          'end': '2026-12-11T09:00:00.000',
        }),
        isNull,
      );
      expect(CalendarEvent.tryFromJson('not-a-map'), isNull);

      final parsed = CalendarEvent.tryFromJson({
        'id': 'e1',
        'title': '讲座',
        'start': '2026-12-11T00:00:00.000',
        'end': '2026-12-12T00:00:00.000',
        'allDay': true,
      });
      expect(parsed, isNotNull);
      expect(parsed!.status, CalendarEventStatus.confirmed);
      expect(parsed.source, CalendarEventSource.manual);
      expect(parsed.allDay, isTrue);
    });

    test('列表排序全天在前，其余按开始时间再按标题', () {
      final entries = [
        CalendarEntry(
          id: 'late',
          kind: CalendarEntryKind.course,
          title: '晚课',
          date: now,
          start: '14:00',
          end: '15:00',
        ),
        CalendarEntry(
          id: 'allDay',
          kind: CalendarEntryKind.event,
          title: '纪念日',
          date: now,
          allDay: true,
        ),
        CalendarEntry(
          id: 'early-b',
          kind: CalendarEntryKind.event,
          title: '早课 B',
          date: now,
          start: '08:00',
          end: '09:00',
        ),
        CalendarEntry(
          id: 'early-a',
          kind: CalendarEntryKind.event,
          title: '早课 A',
          date: now,
          start: '08:00',
          end: '09:00',
        ),
      ]..sort(CalendarEntry.compare);

      expect(entries.map((entry) => entry.id), [
        'allDay',
        'early-a',
        'early-b',
        'late',
      ]);
      expect(calendarTimeRange(entries.first), '全天');
      expect(calendarTimeRange(entries.last), '14:00–15:00');
    });

    test('日期 key 与解析互相可逆，非法日期返回 null', () {
      expect(calendarDayKey(DateTime(2026, 1, 5, 23)), '2026-01-05');
      expect(calendarParseDay('2026-01-05'), DateTime(2026, 1, 5));
      expect(calendarParseDay('2026-13-05'), isNull);
      expect(calendarParseDay('2026-1-5'), isNull);
      expect(calendarParseDay(''), isNull);
    });
  });

  group('冷启动自动更新', () {
    test('未绑定门户时不发起同步', () async {
      source.portalBound = false;
      await controller.onAppStart();
      expect(source.syncCalls, 0);
    });

    test('当天已经成功同步过就复用结果，不重复请求', () async {
      source.successAt = DateTime(2026, 12, 11, 8);
      await controller.onAppStart();
      expect(source.syncCalls, 0);
    });

    test('每天最多自动同步一次，第二次启动不再请求', () async {
      source.successAt = null;
      await controller.onAppStart();
      expect(source.syncCalls, 1);

      await controller.onAppStart();
      expect(source.syncCalls, 1);
    });

    test('自动同步失败不提示用户，手动同步才显示失败原因', () async {
      source
        ..successAt = null
        ..outcome = const CalendarSyncOutcome(ok: false, message: '校园网未连接');
      await controller.onAppStart();
      expect(controller.message, isNull);

      await controller.syncNow();
      expect(controller.message, '校园网未连接');
    });
  });

  group('变化标记', () {
    test('首次同步只建立基线，不产生 new 标记', () async {
      source.fingerprints = {'a': '2026-12-11|09:00|10:00|高等数学|明德楼'};
      await controller.syncNow();
      expect(controller.isBadged(DateTime(2026, 12, 11)), isFalse);
    });

    test('同步后内容变化的未来日期标记 new，点开后清除', () async {
      final today = DateTime(2026, 12, 11);
      final tomorrow = DateTime(2026, 12, 12);
      source.fingerprints = {'a': '2026-12-11|09:00|10:00|高等数学|明德楼'};
      await controller.syncNow();

      source.fingerprints = {
        'a': '2026-12-11|09:00|10:00|高等数学|明德楼',
        'b': '2026-12-12|14:00|15:00|物理实验|实验楼',
      };
      await controller.syncNow();
      expect(controller.isBadged(tomorrow), isTrue);
      expect(controller.isBadged(today), isFalse);

      controller.selectDate(tomorrow);
      expect(controller.isBadged(tomorrow), isFalse);
    });

    test('过去日期即使内容变化也不打扰用户', () async {
      final yesterday = DateTime(2026, 12, 10);
      source.fingerprints = {'a': '2026-12-10|09:00|10:00|旧课|明德楼'};
      await controller.syncNow();

      source.fingerprints = {'a': '2026-12-10|09:00|11:00|旧课|明德楼'};
      await controller.syncNow();
      expect(controller.isBadged(yesterday), isFalse);
    });

    test('待办只在到期当天出现，勾选后仍保留到最后', () async {
      await controller.addTodo('交作业');
      expect(controller.selectedTodos.single.title, '交作业');

      controller.selectDate(DateTime(2026, 12, 12));
      expect(controller.selectedTodos, isEmpty);

      controller.selectDate(now);
      await controller.toggleTodo(controller.selectedTodos.single.id, true);
      expect(controller.selectedTodos.single.done, isTrue);
    });

    test('外部来源快照同步保留手动待办与勾选状态并清理消失项', () async {
      await controller.addTodo('手动待办');
      await controller.syncExternalTodos('chaoxing', [
        CalendarExternalTodo(
          externalId: 'work:1:2',
          title: '示例作业一',
          dueDate: DateTime(2026, 12, 11),
          note: '学习通 · 示例课程 · 23:59 截止',
          payload: const {'hasDetail': true, 'summary': '详情一'},
        ),
        CalendarExternalTodo(
          externalId: 'work:1:3',
          title: '示例作业二',
          dueDate: DateTime(2026, 12, 12),
        ),
      ]);
      expect(controller.todos, hasLength(3));
      expect(controller.countFor(now), 2);
      final external = controller.selectedTodos
          .where((todo) => todo.isExternal)
          .single;
      expect(external.title, '示例作业一');
      expect(external.note, contains('23:59'));
      expect(external.payload['summary'], '详情一');
      expect(controller.isBadged(now), isFalse);

      await controller.toggleTodo(external.id, true);
      await controller.syncExternalTodos('chaoxing', [
        CalendarExternalTodo(
          externalId: 'work:1:2',
          title: '示例作业一（更新）',
          dueDate: DateTime(2026, 12, 13),
          payload: const {'hasDetail': true, 'summary': '详情二'},
        ),
      ]);
      expect(controller.todos, hasLength(2));
      final updated = controller.todos.firstWhere((todo) => todo.isExternal);
      expect(updated.title, '示例作业一（更新）');
      expect(updated.done, isTrue);
      expect(updated.dueDate, DateTime(2026, 12, 13));
      expect(updated.payload['summary'], '详情二');
      expect(
        controller.selectedTodos.where((todo) => todo.isExternal),
        isEmpty,
      );
      controller.selectDate(DateTime(2026, 12, 13));
      expect(controller.selectedTodos.single.title, '示例作业一（更新）');
      expect(
        controller.todos.where(
          (todo) => todo.source == calendarTodoSourceManual,
        ),
        hasLength(1),
      );
      final persisted = await CalendarStore.readTodos();
      final persistedExternal = persisted.firstWhere((todo) => todo.isExternal);
      expect(persistedExternal.externalId, 'work:1:2');
      expect(persistedExternal.payload['summary'], '详情二');
    });
  });

  group('同步并发与状态落盘', () {
    test('并发手动同步共用同一在途请求，不重复调用数据源', () async {
      await controller.ensureStarted();
      final gate = Completer<void>();
      source.syncGate = gate;
      final first = controller.syncNow();
      final second = controller.syncNow();
      await pumpEventQueue();
      expect(source.syncCalls, 1);

      gate.complete();
      await Future.wait([first, second]);
      expect(source.syncCalls, 1);
      expect(controller.syncing, isFalse);
      expect(await CalendarStore.readState(), isA<CalendarStoredState>());
    });

    test('对账与同步排队执行，最终状态与快照都被写入', () async {
      final dayKey = calendarDayKey(DateTime(2026, 12, 11));
      final marker1 = DateTime(2026, 12, 11, 8).toIso8601String();
      final marker2 = DateTime(2026, 12, 11, 8, 30);
      const snapshotKey = 'course:1';
      await CalendarStore.saveSnapshot({
        snapshotKey: '2026-12-11|08:00|09:00|A',
      });
      await CalendarStore.saveState(
        CalendarStoredState(
          lastAutoSyncDate: '2026-12-10',
          lastSeenSyncAt: marker1,
        ),
      );
      source.successAt = marker2;
      source.fingerprints = {snapshotKey: '2026-12-11|08:00|09:00|B'};
      final gate = Completer<void>();
      source.syncGate = gate;
      final syncing = controller.syncNow();
      final reconciling = controller.onAppStart();
      await pumpEventQueue();
      gate.complete();
      await Future.wait([syncing, reconciling]);

      expect(source.syncCalls, 1);
      expect(await CalendarStore.readSnapshot(), {
        snapshotKey: '2026-12-11|08:00|09:00|B',
      });
      final state = await CalendarStore.readState();
      expect(state.lastAutoSyncDate, '2026-12-11');
      expect(state.lastSeenSyncAt, marker2.toIso8601String());
      expect(state.badges, {dayKey});
    });
  });

  group('本地存储', () {
    test('日程、待办、状态与指纹写入后可原样读回', () async {
      final event = _event(
        start: DateTime(2026, 12, 11, 10),
        end: DateTime(2026, 12, 11, 11),
      );
      await CalendarStore.saveEvents([event]);
      final events = await CalendarStore.readEvents();
      expect(events.single.id, event.id);
      expect(events.single.title, '小组会议');

      final todo = CalendarTodo(
        id: 'todo-1',
        title: '交作业',
        dueDate: DateTime(2026, 12, 11),
        createdAt: now,
      );
      await CalendarStore.saveTodos([todo]);
      final todos = await CalendarStore.readTodos();
      expect(todos.single.title, '交作业');
      expect(todos.single.dueDate, DateTime(2026, 12, 11));

      await CalendarStore.saveState(
        const CalendarStoredState(
          lastAutoSyncDate: '2026-12-11',
          badges: {'2026-12-12'},
          lastSeenSyncAt: '2026-12-11T08:00:00.000',
        ),
      );
      final state = await CalendarStore.readState();
      expect(state.lastAutoSyncDate, '2026-12-11');
      expect(state.badges, {'2026-12-12'});
      expect(state.lastSeenSyncAt, '2026-12-11T08:00:00.000');

      await CalendarStore.saveSnapshot({
        'course:1': '2026-12-11|09:00|10:00|课',
      });
      expect(await CalendarStore.readSnapshot(), {
        'course:1': '2026-12-11|09:00|10:00|课',
      });
    });

    test('损坏的存储文件按空数据降级，不抛异常', () async {
      final dir = Directory('${root.path}${Platform.pathSeparator}calendar');
      await dir.create(recursive: true);
      await File(
        '${dir.path}${Platform.pathSeparator}${CalendarStore.eventsFile}',
      ).writeAsString('{not json');

      expect(await CalendarStore.readEvents(), isEmpty);
      expect(await CalendarStore.readState(), isA<CalendarStoredState>());
    });

    test('主文件缺失时回退读取备份，保存后清理临时文件', () async {
      final dir = Directory('${root.path}${Platform.pathSeparator}calendar');
      await dir.create(recursive: true);
      final primary = File(
        '${dir.path}${Platform.pathSeparator}${CalendarStore.eventsFile}',
      );
      final backup = File('${primary.path}.bak');
      final event = _event(
        start: DateTime(2026, 12, 11, 10),
        end: DateTime(2026, 12, 11, 11),
      );
      await backup.writeAsString(
        jsonEncode({
          'schemaVersion': CalendarStore.schemaVersion,
          'events': [event.toJson()],
        }),
      );
      expect((await CalendarStore.readEvents()).single.id, event.id);

      final saved = await CalendarStore.saveEvents([event]);
      expect(saved, isTrue);
      expect(await primary.exists(), isTrue);
      expect(await File('${primary.path}.tmp').exists(), isFalse);
      expect((await CalendarStore.readEvents()).single.id, event.id);
    });

    test('存储目录不可用时保存返回 false 而不是抛异常', () async {
      await File('${root.path}${Platform.pathSeparator}calendar')
          .writeAsString('占用');

      expect(await CalendarStore.saveEvents(const []), isFalse);
      expect(
        await CalendarStore.saveState(const CalendarStoredState()),
        isFalse,
      );
      expect(await CalendarStore.readEvents(), isEmpty);
    });
  });

  group('AI 解析', () {
    test('合法草稿按字段填充并裁掉标题空白', () async {
      final client = _ai(
        () => _jsonBody({
          'events': [
            {
              'title': '  小组会议 ',
              'start': '2026-12-11T10:00:00.000',
              'end': '2026-12-11T11:00:00.000',
              'allDay': false,
              'confidence': 0.9,
              'location': ' 明德楼 302 ',
              'reminderMinutes': 15,
            },
          ],
        }),
      );
      addTearDown(client.close);

      final drafts = await client.parse('明天十点开会');
      expect(drafts.single.title, '小组会议');
      expect(drafts.single.start, '2026-12-11T10:00:00.000');
      expect(drafts.single.location, '明德楼 302');
      expect(drafts.single.reminder, '15');
      expect(drafts.single.confidence, 0.9);
    });

    test('缺少标题或置信度越界都给出可展示的错误', () async {
      final missingTitle = _ai(
        () => _jsonBody({
          'events': [
            {'start': '2026-12-11T10:00:00.000', 'confidence': 0.5},
          ],
        }),
      );
      addTearDown(missingTitle.close);
      await expectLater(
        missingTitle.parse('x'),
        throwsA(
          isA<CalendarAiException>().having(
            (error) => error.message,
            'message',
            '服务器返回的日程缺少标题',
          ),
        ),
      );

      final badConfidence = _ai(
        () => _jsonBody({
          'events': [
            {
              'title': '讲座',
              'start': '2026-12-11T10:00:00.000',
              'confidence': 2,
            },
          ],
        }),
      );
      addTearDown(badConfidence.close);
      await expectLater(
        badConfidence.parse('x'),
        throwsA(
          isA<CalendarAiException>().having(
            (error) => error.message,
            'message',
            '服务器返回的置信度无效',
          ),
        ),
      );
    });

    test('服务端错误状态优先展示服务端错误信息', () async {
      final client = _ai(() => _jsonBody({'error': '解析服务繁忙'}, status: 500));
      addTearDown(client.close);
      await expectLater(
        client.parse('x'),
        throwsA(
          isA<CalendarAiException>().having(
            (error) => error.message,
            'message',
            '解析服务繁忙',
          ),
        ),
      );
    });
  });
}
