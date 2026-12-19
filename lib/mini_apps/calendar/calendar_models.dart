/// 日程与待办的数据模型（不依赖 Flutter）。
library;

/// 日程来源；语音与模型解析出的结果同样需要用户确认后才保存。
enum CalendarEventSource { manual, voice, llm }

/// 日程状态；[pending] 在列表里显示「待确认」，[completed] 显示删除线。
enum CalendarEventStatus { confirmed, pending, completed }

/// 日程状态的中文文案。
String calendarStatusText(CalendarEventStatus status) => switch (status) {
  CalendarEventStatus.confirmed => '已确认',
  CalendarEventStatus.pending => '待确认',
  CalendarEventStatus.completed => '已完成',
};

/// 本地手动日程。
///
/// 全天日程约定：start 为当地当天 00:00，end 为次日 00:00（左闭右开）。
class CalendarEvent {
  const CalendarEvent({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    required this.createdAt,
    required this.updatedAt,
    this.description = '',
    this.allDay = false,
    this.location = '',
    this.reminderMinutes,
    this.source = CalendarEventSource.manual,
    this.status = CalendarEventStatus.confirmed,
  });

  final String id;
  final String title;
  final String description;
  final DateTime start;
  final DateTime end;
  final bool allDay;
  final String location;

  /// 提前提醒分钟；null 表示不提醒（当前只保存，不调度通知）。
  final int? reminderMinutes;
  final CalendarEventSource source;
  final CalendarEventStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// 是否与 [day] 这一自然日相交。
  bool overlapsDay(DateTime day) {
    final startOfDay = DateTime(day.year, day.month, day.day);
    final endOfDay = startOfDay.add(const Duration(days: 1));
    return end.isAfter(startOfDay) && start.isBefore(endOfDay);
  }

  CalendarEvent copyWith({
    String? title,
    String? description,
    DateTime? start,
    DateTime? end,
    bool? allDay,
    String? location,
    int? reminderMinutes,
    bool clearReminder = false,
    CalendarEventSource? source,
    CalendarEventStatus? status,
  }) => CalendarEvent(
    id: id,
    title: title ?? this.title,
    description: description ?? this.description,
    start: start ?? this.start,
    end: end ?? this.end,
    allDay: allDay ?? this.allDay,
    location: location ?? this.location,
    reminderMinutes: clearReminder
        ? null
        : (reminderMinutes ?? this.reminderMinutes),
    source: source ?? this.source,
    status: status ?? this.status,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'start': start.toIso8601String(),
    'end': end.toIso8601String(),
    'allDay': allDay,
    'location': location,
    'reminderMinutes': reminderMinutes,
    'source': source.name,
    'status': status.name,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  /// 宽松读取：坏条目返回 null，由 Store 跳过。
  static CalendarEvent? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = raw['title'];
    final start = DateTime.tryParse('${raw['start'] ?? ''}');
    final end = DateTime.tryParse('${raw['end'] ?? ''}');
    if (id is! String || id.isEmpty || title is! String) return null;
    if (start == null || end == null || !end.isAfter(start)) return null;
    final created = DateTime.tryParse('${raw['createdAt'] ?? ''}') ?? start;
    return CalendarEvent(
      id: id,
      title: title,
      description: '${raw['description'] ?? ''}',
      start: start,
      end: end,
      allDay: raw['allDay'] == true,
      location: '${raw['location'] ?? ''}',
      reminderMinutes: raw['reminderMinutes'] is num
          ? (raw['reminderMinutes'] as num).toInt()
          : null,
      source: CalendarEventSource.values.firstWhere(
        (e) => e.name == raw['source'],
        orElse: () => CalendarEventSource.manual,
      ),
      status: CalendarEventStatus.values.firstWhere(
        (e) => e.name == raw['status'],
        orElse: () => CalendarEventStatus.confirmed,
      ),
      createdAt: created,
      updatedAt: DateTime.tryParse('${raw['updatedAt'] ?? ''}') ?? created,
    );
  }
}

/// 手动添加的待办来源标识。
const String calendarTodoSourceManual = 'manual';

/// 待办事项；[dueDate] 只精确到天。
///
/// [source] 为 [calendarTodoSourceManual] 时是用户手动待办；学习通等外部来源会
/// 写入自己的来源标识与 [externalId]，再次同步时按来源整体替换。
class CalendarTodo {
  const CalendarTodo({
    required this.id,
    required this.title,
    required this.dueDate,
    required this.createdAt,
    this.done = false,
    this.source = calendarTodoSourceManual,
    this.externalId,
    this.note = '',
    this.payload = const <String, Object?>{},
  });

  final String id;
  final String title;
  final DateTime dueDate;
  final bool done;
  final DateTime createdAt;
  final String source;
  final String? externalId;
  final String note;

  /// 外部来源保存的可序列化快照（例如学习通作业详情）；日程模块不解析它。
  final Map<String, Object?> payload;

  bool get isExternal => source != calendarTodoSourceManual;

  CalendarTodo copyWith({
    String? title,
    bool? done,
    DateTime? dueDate,
    String? note,
    Map<String, Object?>? payload,
  }) => CalendarTodo(
    id: id,
    title: title ?? this.title,
    dueDate: dueDate ?? this.dueDate,
    done: done ?? this.done,
    createdAt: createdAt,
    source: source,
    externalId: externalId,
    note: note ?? this.note,
    payload: payload ?? this.payload,
  );

  bool isOn(DateTime day) =>
      dueDate.year == day.year &&
      dueDate.month == day.month &&
      dueDate.day == day.day;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'dueDate':
        '${dueDate.year.toString().padLeft(4, '0')}-'
        '${dueDate.month.toString().padLeft(2, '0')}-'
        '${dueDate.day.toString().padLeft(2, '0')}',
    'done': done,
    'createdAt': createdAt.toIso8601String(),
    if (source != calendarTodoSourceManual) 'source': source,
    if (externalId != null) 'externalId': externalId,
    if (note.isNotEmpty) 'note': note,
    if (payload.isNotEmpty) 'payload': payload,
  };

  static CalendarTodo? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final title = raw['title'];
    final due = DateTime.tryParse('${raw['dueDate'] ?? ''}');
    if (id is! String || id.isEmpty || title is! String || due == null) {
      return null;
    }
    final source = raw['source'];
    final externalId = raw['externalId'];
    final rawPayload = raw['payload'];
    return CalendarTodo(
      id: id,
      title: title,
      dueDate: DateTime(due.year, due.month, due.day),
      done: raw['done'] == true,
      createdAt:
          DateTime.tryParse('${raw['createdAt'] ?? ''}') ?? DateTime.now(),
      source: source is String && source.isNotEmpty
          ? source
          : calendarTodoSourceManual,
      externalId: externalId is String && externalId.isNotEmpty
          ? externalId
          : null,
      note: raw['note'] is String ? raw['note'] as String : '',
      payload: rawPayload is Map
          ? Map<String, Object?>.unmodifiable(
              rawPayload.map((key, value) => MapEntry('$key', value)),
            )
          : const <String, Object?>{},
    );
  }
}

/// 列表项的来源。
enum CalendarEntryKind {
  event,
  course,
  exam,
  other,
  partnerCourse,
  partnerExam,
}

/// 当天列表的统一条目：手动日程、课程、考试或其他教务日程。
class CalendarEntry {
  const CalendarEntry({
    required this.id,
    required this.kind,
    required this.title,
    required this.date,
    this.start = '',
    this.end = '',
    this.allDay = false,
    this.location = '',
    this.note = '',
    this.status = CalendarEventStatus.confirmed,
    this.color,
    this.eventId,
  });

  final String id;
  final CalendarEntryKind kind;
  final String title;
  final DateTime date;

  /// 'HH:mm'；空串表示没有时刻（全天或时刻表未同步）。
  final String start;
  final String end;
  final bool allDay;
  final String location;
  final String note;
  final CalendarEventStatus status;
  final int? color;

  /// 手动日程的 id；课程/考试为 null。
  final String? eventId;

  int get startMinutes => _minutesOf(start) ?? -1;

  bool get isAllDay => allDay || start.isEmpty;

  /// 排序：全天在前，其余按开始时间，时间相同按标题。
  static int compare(CalendarEntry a, CalendarEntry b) {
    if (a.isAllDay != b.isAllDay) return a.isAllDay ? -1 : 1;
    final byStart = a.startMinutes.compareTo(b.startMinutes);
    if (byStart != 0) return byStart;
    return a.title.compareTo(b.title);
  }

  static int? _minutesOf(String raw) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(raw.trim());
    if (match == null) return null;
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    if (hour > 23 || minute > 59) return null;
    return hour * 60 + minute;
  }
}

/// 'HH:mm'。
String calendarClock(DateTime value) =>
    '${value.hour.toString().padLeft(2, '0')}:'
    '${value.minute.toString().padLeft(2, '0')}';

/// 列表里的时间显示：全天 / 'HH:mm–HH:mm' / 'HH:mm'。
String calendarTimeRange(CalendarEntry entry) {
  if (entry.isAllDay) return '全天';
  if (entry.end.isEmpty) return entry.start;
  return '${entry.start}–${entry.end}';
}
