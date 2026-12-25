import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/logging/app_log.dart';
import '../../core/schedule/calendar_source.dart';
import '../../core/schedule/external_calendar_todos.dart';
import 'calendar_ai.dart';
import 'calendar_models.dart';
import 'calendar_store.dart';

/// 日程页的状态与业务编排。
///
/// 数据来源分三块，互不复制：
/// - 手动日程与待办：本模块自己的 JSON 存储；
/// - 课程、考试与其他教务日程：通过 [CalendarSchool] 读取课表小程序的数据；
/// - 同步标记：对比课表内容指纹，把有变化的日期记成 `new` 标记。
///
/// 登录、绑定门户与课表页下拉都由课表小程序自己完成同步；这里监听
/// [CalendarSchoolSource.changes] 与 [CalendarSchoolSource.lastSyncSuccessAt]
/// 补算变化标记，不重复发起请求。
class CalendarController extends ChangeNotifier {
  CalendarController._({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    final today = calendarDay(_clock());
    _selected = today;
    _visibleMonth = DateTime(today.year, today.month);
  }

  static final _log = AppLog.logger('calendar.controller');

  static final instance = CalendarController._();

  /// 测试用：注入时钟，避免依赖真实当天。
  @visibleForTesting
  factory CalendarController.forTesting({DateTime Function()? clock}) =>
      CalendarController._(clock: clock);

  final DateTime Function() _clock;

  final List<CalendarEvent> _events = [];
  final List<CalendarTodo> _todos = [];
  final Set<String> _badges = <String>{};
  Map<String, String> _snapshot = <String, String>{};
  CalendarStoredState _stored = const CalendarStoredState();

  final Map<String, List<CalendarEntry>> _entryCache = {};
  final Map<
    String,
    ({
      int count,
      bool hasExam,
      bool coursesCompleted,
      bool hasHomeworkDue,
      int minute,
    })
  > _dayCache = {};

  DateTime _selected = DateTime.now();
  DateTime _visibleMonth = DateTime.now();
  bool _loading = true;
  bool _syncing = false;
  bool _started = false;
  bool _disposed = false;
  Future<void>? _starting;
  Future<void>? _syncTask;
  Future<void> _stateQueue = Future<void>.value();
  String? _message;

  CalendarSchoolSource? _attachedSource;
  Timer? _sourceDebounce;
  Future<void>? _reconciling;

  /// 页面加载中。
  bool get loading => _loading;

  /// 正在同步课表/考试。
  bool get syncing => _syncing;

  /// 一次性提示；展示后调用 [clearMessage]。
  String? get message => _message;

  DateTime get selectedDate => _selected;

  DateTime get visibleMonth => _visibleMonth;

  List<CalendarTodo> get todos => List.unmodifiable(_todos);

  /// 当前选中日期的统一列表（手动日程 + 课程 + 考试 + 其他）。
  List<CalendarEntry> get selectedEntries =>
      List.unmodifiable(_entriesFor(_selected));

  /// 当前选中日期的待办。
  List<CalendarTodo> get selectedTodos =>
      [
        for (final todo in _todos)
          if (todo.isOn(_selected)) todo,
      ]..sort((a, b) {
        if (a.done != b.done) return a.done ? 1 : -1;
        return a.createdAt.compareTo(b.createdAt);
      });

  /// 当前视图月份的所有手动日程（搜索、管理用）。
  List<CalendarEvent> get events => List.unmodifiable(_events);

  /// 该日期是否有未查看的更新标记。
  bool isBadged(DateTime day) => _badges.contains(calendarDayKey(day));

  /// 该日期条目数（月历里的底色分档）。
  int countFor(DateTime day) => _daySummary(day).count;

  /// 该日期是否有尚未结束的考试（月历日期格上的「考」标记）。
  bool hasExam(DateTime day) => _daySummary(day).hasExam;

  /// 该日期的课程是否全部结束。
  bool coursesCompleted(DateTime day) => _daySummary(day).coursesCompleted;

  /// 该日期是否有尚未完成的待办截止。
  bool hasHomeworkDue(DateTime day) => _daySummary(day).hasHomeworkDue;

  ({
    int count,
    bool hasExam,
    bool coursesCompleted,
    bool hasHomeworkDue,
    int minute,
  }) _daySummary(DateTime day) {
    final key = calendarDayKey(day);
    final now = _clock();
    final minute = now.hour * 60 + now.minute;
    final cached = _dayCache[key];
    if (cached != null &&
        (calendarDay(day) != calendarDay(now) || cached.minute == minute)) {
      return cached;
    }
    var count = 0;
    var hasHomeworkDue = false;
    for (final event in _events) {
      if (event.overlapsDay(day)) count++;
    }
    for (final todo in _todos) {
      if (todo.isOn(day)) {
        count++;
        if (!todo.done) hasHomeworkDue = true;
      }
    }
    var hasExam = false;
    var coursesCompleted = false;
    final source = CalendarSchool.source;
    if (source != null) {
      try {
        final courses = source.coursesOn(day);
        count += courses.length;
        coursesCompleted = courses.isNotEmpty &&
            courses.every((course) => _hasEnded(day, course.end));
        final items = source.scheduleItemsOn(day);
        count += items.length;
        hasExam = items.any(
          (item) => item.isExam && !_hasEnded(day, item.end),
        );
      } catch (error, stackTrace) {
        _log.warning(
          'source.read_failed',
          fields: {'stage': 'count'},
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    final summary = (
      count: count,
      hasExam: hasExam,
      coursesCompleted: coursesCompleted,
      hasHomeworkDue: hasHomeworkDue,
      minute: minute,
    );
    _dayCache[key] = summary;
    return summary;
  }

  bool _hasEnded(DateTime day, String end) {
    final today = calendarDay(_clock());
    final date = calendarDay(day);
    if (date.isBefore(today)) return true;
    if (date.isAfter(today) || end.isEmpty) return false;
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(end.trim());
    if (match == null) return false;
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    if (hour > 23 || minute > 59) return false;
    final now = _clock();
    return !DateTime(
      date.year,
      date.month,
      date.day,
      hour,
      minute,
    ).isAfter(now);
  }

  /// 首次进入时读本地数据并接管课表通知。
  Future<void> ensureStarted() {
    if (_started) return Future<void>.value();
    return _starting ??= _start();
  }

  Future<void> _start() async {
    final loaded = await Future.wait<Object>([
      CalendarStore.readEvents(),
      CalendarStore.readTodos(),
      CalendarStore.readState(),
      CalendarStore.readSnapshot(),
    ]);
    _events
      ..clear()
      ..addAll(loaded[0] as List<CalendarEvent>);
    _todos
      ..clear()
      ..addAll(loaded[1] as List<CalendarTodo>);
    _stored = loaded[2] as CalendarStoredState;
    _snapshot = Map<String, String>.of(loaded[3] as Map<String, String>);
    _badges
      ..clear()
      ..addAll(_stored.badges);
    _attachSource();
    final source = CalendarSchool.source;
    if (source != null) {
      try {
        await source.ensureReady();
      } catch (error, stackTrace) {
        _log.warning(
          'source.start_failed',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    _refreshAll();
    _started = true;
    _loading = false;
    _notify();
    // 登录、课表页或冷启动可能已经完成同步，这里补算变化标记。
    unawaited(_reconcileSync());
  }

  void _attachSource() {
    final source = CalendarSchool.source;
    if (identical(source, _attachedSource)) return;
    _attachedSource?.changes.removeListener(_onSourceChanged);
    _attachedSource = source;
    source?.changes.addListener(_onSourceChanged);
  }

  void _onSourceChanged() {
    _sourceDebounce?.cancel();
    _sourceDebounce = Timer(const Duration(milliseconds: 150), () {
      _refreshAll();
      _notify();
      unawaited(_reconcileSync());
    });
  }

  /// 课表完成一次成功同步后，对比内容指纹并给变化日期打标记。
  Future<void> _reconcileSync() {
    final pending = _reconciling;
    if (pending != null) return pending;
    final future = _reconcileSyncNow();
    _reconciling = future;
    return future.whenComplete(() {
      if (identical(_reconciling, future)) _reconciling = null;
    });
  }

  /// 串行执行会修改 `_snapshot` / `_stored` / `_badges` 并落盘的操作，
  /// 避免对账与同步交错覆盖彼此结果。
  Future<T> _serializedState<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _stateQueue = _stateQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<void> _reconcileSyncNow() => _serializedState(() async {
    final source = CalendarSchool.source;
    if (source == null) return;
    final successAt = source.lastSyncSuccessAt;
    if (successAt == null) return;
    final marker = successAt.toIso8601String();
    if (marker == _stored.lastSeenSyncAt) return;
    Map<String, String> after;
    try {
      after = source.contentFingerprints();
    } catch (error, stackTrace) {
      _log.warning('fingerprint.failed', error: error, stackTrace: stackTrace);
      return;
    }
    var changed = false;
    if (_snapshot.isNotEmpty) {
      final days = _diffDays(_snapshot, after);
      if (days.isNotEmpty) {
        _badges.addAll(days);
        changed = true;
      }
    }
    _snapshot = after;
    _stored = _stored.copyWith(lastSeenSyncAt: marker);
    await CalendarStore.saveSnapshot(after);
    await _persistStateLocked();
    if (changed) {
      _refreshAll();
      _notify();
    }
  });

  /// 手动或自动同步一次；未绑定时只提示，不弹错误。
  ///
  /// 手动与自动共用同一个在途任务，避免启动时的自动同步与按钮重复请求；
  /// 已有任务在跑时调用方会等待它结束。
  Future<void> syncNow({bool automatic = false}) async {
    await ensureStarted();
    if (_syncTask case final running?) {
      await running;
      return;
    }
    final source = CalendarSchool.source;
    if (source == null) {
      _message = '课表模块不可用，无法更新课程与考试';
      _notify();
      return;
    }
    _syncing = true;
    final task = _syncWithSource(source, automatic: automatic);
    _syncTask = task;
    if (!automatic) _message = null;
    _notify();
    try {
      await task;
    } finally {
      if (identical(_syncTask, task)) {
        _syncTask = null;
        _syncing = false;
        _notify();
      }
    }
  }

  Future<void> _syncWithSource(
    CalendarSchoolSource source, {
    required bool automatic,
  }) async {
    try {
      final outcome = await source.sync();
      if (!outcome.ok) {
        if (!automatic) {
          _message = outcome.message ?? '更新失败，请稍后重试';
        }
        return;
      }
      final after = source.contentFingerprints();
      await _serializedState(() async {
        final days = _snapshot.isEmpty
            ? <String>{}
            : _diffDays(_snapshot, after);
        if (days.isNotEmpty) _badges.addAll(days);
        _snapshot = after;
        _stored = _stored.copyWith(
          lastSeenSyncAt:
              source.lastSyncSuccessAt?.toIso8601String() ??
              _clock().toIso8601String(),
          lastAutoSyncDate: calendarDayKey(_clock()),
        );
        await CalendarStore.saveSnapshot(after);
        await _persistStateLocked();
        if (!automatic) {
          _message = days.isEmpty ? '已更新，没有新的变化' : '已更新课程与考试';
        }
        _refreshAll();
      });
    } catch (error, stackTrace) {
      _log.warning('sync.failed', error: error, stackTrace: stackTrace);
      if (!automatic) _message = '更新失败，请稍后重试';
    }
  }

  /// App 冷启动：每天最多自动更新一次。
  Future<void> onAppStart() async {
    await ensureStarted();
    final source = CalendarSchool.source;
    if (source == null || !source.portalBound) return;
    final today = calendarDayKey(_clock());
    if (_stored.lastAutoSyncDate == today) return;
    final successAt = source.lastSyncSuccessAt;
    if (successAt != null && calendarDayKey(successAt) == today) {
      await _reconcileSync();
    } else {
      await syncNow(automatic: true);
    }
  }

  /// 选择日期并清除该日期的更新标记。
  void selectDate(DateTime day) {
    final normalized = calendarDay(day);
    final changed = normalized != _selected;
    _selected = normalized;
    _visibleMonth = DateTime(normalized.year, normalized.month);
    final badgeCleared = _clearBadge(normalized);
    if (badgeCleared) unawaited(_persistState());
    if (changed || badgeCleared) _notify();
  }

  /// 只切换月份（翻页时），不改变选中日期。
  void showMonth(DateTime month) {
    final normalized = DateTime(month.year, month.month);
    if (normalized == _visibleMonth) return;
    _visibleMonth = normalized;
    _notify();
  }

  void selectToday() => selectDate(_clock());

  bool _clearBadge(DateTime day) => _badges.remove(calendarDayKey(day));

  /// 清除提示条。
  void clearMessage() {
    if (_message == null) return;
    _message = null;
    _notify();
  }

  /// 新增或更新一条手动日程。
  Future<CalendarEvent> saveEvent({
    CalendarEvent? existing,
    required String title,
    required DateTime start,
    required DateTime end,
    bool allDay = false,
    String location = '',
    String description = '',
    int? reminderMinutes,
    CalendarEventSource source = CalendarEventSource.manual,
    CalendarEventStatus status = CalendarEventStatus.confirmed,
  }) async {
    await ensureStarted();
    final now = _clock();
    final id = existing?.id ?? _newId(now);
    final event = CalendarEvent(
      id: id,
      title: title.trim(),
      description: description.trim(),
      start: start,
      end: end,
      allDay: allDay,
      location: location.trim(),
      reminderMinutes: reminderMinutes,
      source: existing?.source ?? source,
      status: status,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    final index = _events.indexWhere((e) => e.id == id);
    if (index >= 0) {
      _events[index] = event;
    } else {
      _events.add(event);
    }
    await CalendarStore.saveEvents(_events);
    _refreshAll();
    _notify();
    return event;
  }

  /// 删除手动日程并返回被删除的对象，便于撤销。
  Future<CalendarEvent?> deleteEvent(String id) async {
    final index = _events.indexWhere((e) => e.id == id);
    if (index < 0) return null;
    final removed = _events.removeAt(index);
    await CalendarStore.saveEvents(_events);
    _refreshAll();
    _notify();
    return removed;
  }

  /// 撤销删除。
  Future<void> restoreEvent(CalendarEvent event) async {
    if (_events.any((e) => e.id == event.id)) return;
    _events.add(event);
    await CalendarStore.saveEvents(_events);
    _refreshAll();
    _notify();
  }

  /// 新增待办。
  Future<void> addTodo(String title, {DateTime? dueDate}) async {
    await ensureStarted();
    final text = title.trim();
    if (text.isEmpty) return;
    _todos.add(
      CalendarTodo(
        id: _newId(_clock()),
        title: text,
        dueDate: calendarDay(dueDate ?? _selected),
        createdAt: _clock(),
      ),
    );
    await CalendarStore.saveTodos(_todos);
    _refreshAll();
    _notify();
  }

  /// 勾选/取消待办。
  Future<void> toggleTodo(String id, bool done) async {
    final index = _todos.indexWhere((todo) => todo.id == id);
    if (index < 0) return;
    _todos[index] = _todos[index].copyWith(done: done);
    await CalendarStore.saveTodos(_todos);
    _refreshAll();
    _notify();
  }

  /// 删除待办。
  Future<void> deleteTodo(String id) async {
    final removed = _todos.length;
    _todos.removeWhere((todo) => todo.id == id);
    if (_todos.length == removed) return;
    await CalendarStore.saveTodos(_todos);
    _refreshAll();
    _notify();
  }

  /// 用完整快照替换某个外部来源的待办，手动待办与其他来源不受影响。
  ///
  /// 已存在的同来源待办保留本地勾选状态和创建时间，并更新标题、到期日与说明；
  /// 新快照里没有的旧项会被移除，因此学习通里已完成或消失的作业会自动从日历
  /// 待办中清理。
  Future<void> syncExternalTodos(
    String source,
    List<CalendarExternalTodo> items,
  ) async {
    final key = source.trim();
    if (key.isEmpty || key == calendarTodoSourceManual) return;
    await ensureStarted();
    final now = _clock();
    final existing = <String, CalendarTodo>{};
    final updated = <CalendarTodo>[];
    for (final todo in _todos) {
      if (todo.source != key) {
        updated.add(todo);
        continue;
      }
      final externalId = todo.externalId;
      if (externalId != null && externalId.isNotEmpty) {
        existing[externalId] = todo;
      }
    }
    final seen = <String>{};
    for (final item in items) {
      final externalId = item.externalId.trim();
      final title = item.title.trim();
      if (externalId.isEmpty || title.isEmpty || !seen.add(externalId)) {
        continue;
      }
      final dueDate = calendarDay(item.dueDate);
      final note = item.note.trim();
      final payload = item.payload;
      final previous = existing[externalId];
      if (previous != null) {
        updated.add(
          previous.copyWith(
            title: title,
            dueDate: dueDate,
            note: note,
            payload: payload,
          ),
        );
      } else {
        updated.add(
          CalendarTodo(
            id: 'external:$key:$externalId',
            title: title,
            dueDate: dueDate,
            createdAt: now,
            source: key,
            externalId: externalId,
            note: note,
            payload: payload,
          ),
        );
      }
    }
    if (_sameTodos(_todos, updated)) return;
    _todos
      ..clear()
      ..addAll(updated);
    await CalendarStore.saveTodos(_todos);
    _refreshAll();
    _notify();
  }

  static bool _sameTodos(List<CalendarTodo> a, List<CalendarTodo> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final left = a[i];
      final right = b[i];
      if (left.id != right.id ||
          left.title != right.title ||
          left.dueDate != right.dueDate ||
          left.done != right.done ||
          left.createdAt != right.createdAt ||
          left.source != right.source ||
          left.externalId != right.externalId ||
          left.note != right.note ||
          !mapEquals(left.payload, right.payload)) {
        return false;
      }
    }
    return true;
  }

  /// 在手动日程里按标题、备注、地点做关键词检索；空查询返回空列表。
  List<CalendarEvent> search(String query) {
    final keywords = query
        .trim()
        .replaceAll(RegExp('什么时候|哪一天|几号|截止|到期|结束|请问|帮我查一下|[？?啊呀呢]'), '')
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    if (keywords.isEmpty) return const [];
    final matched = [
      for (final event in _events)
        if (keywords.every(
          (word) => [
            event.title,
            event.description,
            event.location,
          ].join(' ').toLowerCase().contains(word.toLowerCase()),
        ))
          event,
    ]..sort((a, b) => a.start.compareTo(b.start));
    return matched;
  }

  /// 使用 AI 解析一段自然语言。
  Future<List<CalendarAiDraft>> parseWithAi(
    String text, {
    CalendarAiClient? client,
  }) async {
    await ensureStarted();
    final ai = client ?? CalendarAiClient();
    try {
      return await ai.parse(text, recent: _events);
    } finally {
      if (client == null) ai.close();
    }
  }

  /// 把 AI 草稿转成待保存的时间；非法输入抛 [FormatException]。
  static ({DateTime start, DateTime end, bool allDay}) draftRange(
    CalendarAiDraft draft,
  ) {
    final start = DateTime.tryParse(draft.start);
    final end = DateTime.tryParse(draft.end);
    if (start == null) throw const FormatException('开始时间格式不正确');
    if (end == null) throw const FormatException('结束时间格式不正确');
    if (!end.isAfter(start)) throw const FormatException('结束时间必须晚于开始时间');
    return (start: start, end: end, allDay: draft.allDay);
  }

  List<CalendarEntry> _entriesFor(DateTime day) {
    final key = calendarDayKey(day);
    final cached = _entryCache[key];
    if (cached != null) return cached;
    final entries = <CalendarEntry>[];
    for (final event in _events) {
      if (!event.overlapsDay(day)) continue;
      entries.add(
        CalendarEntry(
          id: 'event:${event.id}',
          kind: CalendarEntryKind.event,
          title: event.title,
          date: day,
          start: event.allDay ? '' : calendarClock(event.start),
          end: event.allDay ? '' : calendarClock(event.end),
          allDay: event.allDay,
          location: event.location,
          note: event.description,
          status: event.status,
          eventId: event.id,
        ),
      );
    }
    final source = CalendarSchool.source;
    if (source != null) {
      try {
        for (final course in source.coursesOn(day)) {
          entries.add(
            CalendarEntry(
              id: course.id,
              kind: course.isPartner
                  ? CalendarEntryKind.partnerCourse
                  : CalendarEntryKind.course,
              title: course.title,
              date: day,
              start: course.start,
              end: course.end,
              location: course.location,
              note: course.teacher,
              color: course.color,
            ),
          );
        }
        for (final item in source.scheduleItemsOn(day)) {
          entries.add(
            CalendarEntry(
              id: item.id,
              kind: item.isExam
                  ? (item.isPartner
                        ? CalendarEntryKind.partnerExam
                        : CalendarEntryKind.exam)
                  : CalendarEntryKind.other,
              title: item.title,
              date: day,
              start: item.start,
              end: item.end,
              location: item.location,
              note: item.note,
            ),
          );
        }
      } catch (error, stackTrace) {
        _log.warning(
          'source.read_failed',
          fields: {'stage': 'entries'},
          error: error,
          stackTrace: stackTrace,
        );
      }
    }
    entries.sort(CalendarEntry.compare);
    _entryCache[key] = entries;
    return entries;
  }

  void _refreshAll() {
    _entryCache.clear();
    _dayCache.clear();
  }

  Set<String> _diffDays(Map<String, String> before, Map<String, String> after) {
    final today = calendarDayKey(_clock());
    final days = <String>{};
    for (final key in {...before.keys, ...after.keys}) {
      if (before[key] == after[key]) continue;
      for (final value in [before[key], after[key]]) {
        if (value == null) continue;
        final day = value.split('|').first;
        // 过去日期即使有变化也不再打扰用户。
        if (day.compareTo(today) < 0) continue;
        days.add(day);
      }
    }
    return days;
  }

  Future<void> _persistState() => _serializedState(_persistStateLocked);

  Future<void> _persistStateLocked() async {
    _stored = _stored.copyWith(badges: Set<String>.of(_badges));
    await CalendarStore.saveState(_stored);
  }

  static String _newId(DateTime now) =>
      '${now.microsecondsSinceEpoch}-${_sequence++}';

  static int _sequence = 0;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _sourceDebounce?.cancel();
    _attachedSource?.changes.removeListener(_onSourceChanged);
    super.dispose();
  }
}
