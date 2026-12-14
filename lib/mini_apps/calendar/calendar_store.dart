import 'dart:convert';
import 'dart:io';

import '../../core/app_directories.dart';
import '../../core/logging/app_log.dart';
import 'calendar_models.dart';

/// 日程页持久化的轻量状态。
class CalendarStoredState {
  const CalendarStoredState({
    this.lastAutoSyncDate,
    this.badges = const <String>{},
    this.lastSeenSyncAt,
  });

  /// 最近一次自动同步的日期（'yyyy-MM-dd'），用于「每天启动只更新一次」。
  final String? lastAutoSyncDate;

  /// 同步后有变化、还没被点开查看的日期（'yyyy-MM-dd'）。
  final Set<String> badges;

  /// 上次用于比较的课表成功同步时间（ISO8601）。
  final String? lastSeenSyncAt;

  CalendarStoredState copyWith({
    String? lastAutoSyncDate,
    Set<String>? badges,
    String? lastSeenSyncAt,
  }) => CalendarStoredState(
    lastAutoSyncDate: lastAutoSyncDate ?? this.lastAutoSyncDate,
    badges: badges ?? this.badges,
    lastSeenSyncAt: lastSeenSyncAt ?? this.lastSeenSyncAt,
  );

  Map<String, dynamic> toJson() => {
    'schemaVersion': CalendarStore.schemaVersion,
    if (lastAutoSyncDate != null) 'lastAutoSyncDate': lastAutoSyncDate,
    'badges': badges.toList()..sort(),
    if (lastSeenSyncAt != null) 'lastSeenSyncAt': lastSeenSyncAt,
  };

  static CalendarStoredState fromJson(Object? raw) {
    if (raw is! Map) return const CalendarStoredState();
    final badges = raw['badges'];
    return CalendarStoredState(
      lastAutoSyncDate: raw['lastAutoSyncDate'] is String
          ? raw['lastAutoSyncDate'] as String
          : null,
      badges: {
        if (badges is List)
          for (final item in badges)
            if (item is String && item.isNotEmpty) item,
      },
      lastSeenSyncAt: raw['lastSeenSyncAt'] is String
          ? raw['lastSeenSyncAt'] as String
          : null,
    );
  }
}

/// 日程与待办的本地存储。
///
/// 与课表、成绩的约定一致：文件带 schemaVersion，损坏条目跳过，写入失败退化成
/// 「没有存储」，不影响 widget 测试（没有平台通道）。文件放在
/// `getApplicationDocumentsDirectory()/calendar/`。
abstract final class CalendarStore {
  static final _log = AppLog.logger('calendar.store');

  static const int schemaVersion = 1;
  static const String eventsFile = 'events.json';
  static const String todosFile = 'todos.json';
  static const String stateFile = 'state.json';
  static const String snapshotFile = 'snapshot.json';

  static Future<File?> _file(String name) async {
    try {
      final base = await AppDirectories.applicationDocuments();
      final dir = Directory('${base.path}${Platform.pathSeparator}calendar');
      if (!await dir.exists()) await dir.create(recursive: true);
      return File('${dir.path}${Platform.pathSeparator}$name');
    } catch (error) {
      _log.debug(
        'storage.unavailable',
        fields: {'error_type': error.runtimeType.toString()},
      );
      return null;
    }
  }

  static Future<Map<String, dynamic>> _read(String name) async {
    final file = await _file(name);
    if (file == null) return const {};
    try {
      final target = await file.exists() ? file : File('${file.path}.bak');
      if (!await target.exists()) return const {};
      final decoded = jsonDecode(await target.readAsString());
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('顶层不是对象');
      }
      return decoded;
    } catch (error, stackTrace) {
      _log.warning(
        'json.read_failed',
        fields: {'file_kind': name},
        error: error,
        stackTrace: stackTrace,
      );
      return const {};
    }
  }

  static Future<bool> _write(String name, Map<String, dynamic> values) async {
    final file = await _file(name);
    if (file == null) return false;
    final temporary = File('${file.path}.tmp');
    try {
      final payload = <String, dynamic>{
        ...values,
        'schemaVersion': schemaVersion,
      };
      await temporary.writeAsString(jsonEncode(payload), flush: true);
      await _replace(file, temporary, name);
      return true;
    } catch (error, stackTrace) {
      _log.warning(
        'json.write_failed',
        fields: {'file_kind': name},
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    }
  }

  /// 优先用重命名原子替换；平台不允许覆盖时改走备份再替换，失败则恢复原文件。
  static Future<void> _replace(File target, File temporary, String name) async {
    try {
      await temporary.rename(target.path);
      return;
    } on FileSystemException {
      // 继续尝试备份替换。
    }
    final backup = File('${target.path}.bak');
    if (await target.exists()) {
      if (await backup.exists()) await backup.delete();
      await target.rename(backup.path);
    }
    try {
      await temporary.rename(target.path);
    } catch (error, stackTrace) {
      if (!await target.exists() && await backup.exists()) {
        try {
          await backup.rename(target.path);
        } catch (restoreError, restoreStack) {
          _log.warning(
            'json.restore_failed',
            fields: {'file_kind': name},
            error: restoreError,
            stackTrace: restoreStack,
          );
        }
      }
      _log.warning(
        'json.replace_failed',
        fields: {'file_kind': name},
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
    try {
      if (await backup.exists()) await backup.delete();
    } catch (error) {
      _log.debug(
        'json.backup_cleanup_failed',
        fields: {'file_kind': name, 'error_type': error.runtimeType.toString()},
      );
    }
  }

  static List<Object?> _list(Map<String, dynamic> raw, String key) {
    final value = raw[key];
    return value is List ? value : const [];
  }

  static Future<List<CalendarEvent>> readEvents() => _log.inSpan(() async {
    final raw = await _read(eventsFile);
    return [
      for (final item in _list(raw, 'events')) ?CalendarEvent.tryFromJson(item),
    ];
  });

  static Future<bool> saveEvents(List<CalendarEvent> events) => _log.inSpan(
    () => _write(eventsFile, {
      'events': [for (final e in events) e.toJson()],
    }),
  );

  static Future<List<CalendarTodo>> readTodos() => _log.inSpan(() async {
    final raw = await _read(todosFile);
    return [
      for (final item in _list(raw, 'todos')) ?CalendarTodo.tryFromJson(item),
    ];
  });

  static Future<bool> saveTodos(List<CalendarTodo> todos) => _log.inSpan(
    () => _write(todosFile, {
      'todos': [for (final t in todos) t.toJson()],
    }),
  );

  static Future<CalendarStoredState> readState() => _log.inSpan(
    () async => CalendarStoredState.fromJson(await _read(stateFile)),
  );

  static Future<bool> saveState(CalendarStoredState state) =>
      _log.inSpan(() => _write(stateFile, state.toJson()));

  static Future<Map<String, String>> readSnapshot() => _log.inSpan(() async {
    final raw = await _read(snapshotFile);
    final entries = raw['entries'];
    if (entries is! Map) return <String, String>{};
    return {
      for (final entry in entries.entries)
        if (entry.key is String && entry.value is String)
          entry.key as String: entry.value as String,
    };
  });

  static Future<bool> saveSnapshot(Map<String, String> snapshot) =>
      _log.inSpan(() => _write(snapshotFile, {'entries': snapshot}));
}
