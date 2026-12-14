import 'dart:convert';
import 'dart:io';

import '../../core/app_directories.dart';
import '../../core/logging/app_log.dart';
import '../../core/refresh/silent_refresh.dart';
import 'electricity_models.dart';

/// 电费小程序的本地存储：绑定的宿舍 + 历史电量，都是普通 JSON 文件，放在应用
/// 文档目录下的 `electricity/`。数据不敏感，不占安全存储。
///
/// 历史文件结构（按宿舍分区，换宿舍不清旧数据）：
/// ```json
/// {
///   "<room.key>": {
///     "2026-09-19": [ {"t": "14:32", "kwh": 23.45}, ... ],
///     "2026-09-18": [ ... ]
///   }
/// }
/// ```
class ElectricityStore {
  ElectricityStore._();
  static final _log = AppLog.logger('electricity.store');

  static Future<Directory?> _dir() async {
    try {
      final base = await AppDirectories.applicationDocuments();
      final dir = Directory('${base.path}${Platform.pathSeparator}electricity');
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    } catch (error, stackTrace) {
      _log.warning(
        'storage.unavailable',
        error: error,
        stackTrace: stackTrace,
        fields: {
          'reason_code': 'electricity_storage_unavailable',
          'outcome': 'memory_fallback',
        },
      );
      // widget 测试等没有平台通道的环境，退化成「没有存储」。
      return null;
    }
  }

  static Future<File?> _file(String name) async {
    final dir = await _dir();
    return dir == null
        ? null
        : File('${dir.path}${Platform.pathSeparator}$name');
  }

  /// 串行化读改写操作，避免并发追加或更新时间戳互相覆盖。
  static Future<void> _pendingWrite = Future<void>.value();

  static Future<void> _serialized(Future<void> Function() action) {
    final result = _pendingWrite.then((_) => action());
    _pendingWrite = result.then<void>((_) {}, onError: (_, _) {});
    return result;
  }

  static Future<Map<String, dynamic>> _readJson(String name) =>
      _log.inSpan(() async {
        try {
          final file = await _file(name);
          if (file == null) return {};
          final target = await file.exists() ? file : File('${file.path}.bak');
          if (!await target.exists()) return {};
          final decoded = jsonDecode(await target.readAsString());
          if (decoded is Map<String, dynamic>) return decoded;
          _log.warning(
            'cache.schema_invalid',
            fields: {
              'file_kind': name,
              'reason_code': 'cache_root_not_object',
              'outcome': 'cache_fallback',
            },
          );
          return {};
        } catch (error, stackTrace) {
          _log.warning(
            'cache.read_failed',
            error: error,
            stackTrace: stackTrace,
            fields: {'file_kind': name, 'outcome': 'cache_fallback'},
          );
          return {};
        }
      });

  static Future<void> _writeJson(String name, Map<String, dynamic> data) =>
      _log.inSpan(() async {
        final file = await _file(name);
        if (file == null) {
          SilentRefresh.degradeCurrent(reason: 'storage_unavailable');
          return;
        }
        final temporary = File('${file.path}.tmp');
        try {
          await temporary.writeAsString(jsonEncode(data), flush: true);
          await _replaceFile(file, temporary, name);
        } catch (error, stackTrace) {
          SilentRefresh.degradeCurrent(reason: 'cache_write_failed');
          _log.warning(
            'cache.write_failed',
            error: error,
            stackTrace: stackTrace,
            fields: {'file_kind': name, 'outcome': 'memory_fallback'},
          );
        }
      });

  /// 用临时文件替换目标文件；部分平台不允许直接覆盖已存在文件，
  /// 此时先把旧文件改名为备份，失败则尝试恢复，避免丢失原数据。
  static Future<void> _replaceFile(
    File target,
    File temporary,
    String name,
  ) async {
    try {
      await temporary.rename(target.path);
      return;
    } on FileSystemException {
      // 继续走备份替换。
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
            'cache.restore_failed',
            error: restoreError,
            stackTrace: restoreStack,
            fields: {'file_kind': name},
          );
        }
      }
      _log.warning(
        'cache.replace_failed',
        error: error,
        stackTrace: stackTrace,
        fields: {'file_kind': name},
      );
      rethrow;
    }
    try {
      if (await backup.exists()) await backup.delete();
    } catch (error) {
      // 目标已经写入成功，旧备份清不掉不影响本次结果。
      _log.debug(
        'cache.backup_cleanup_failed',
        fields: {'file_kind': name, 'error_type': error.runtimeType.toString()},
      );
    }
  }

  // ==================== 宿舍 ====================

  static const _roomFile = 'room.json';

  static Future<ElecRoom?> readRoom() async {
    final json = await _readJson(_roomFile);
    if (json.isEmpty) return null;
    try {
      return ElecRoom.fromJson(json);
    } catch (error, stackTrace) {
      _log.warning(
        'room_cache.parse_failed',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  static Future<void> saveRoom(ElecRoom room) =>
      _writeJson(_roomFile, room.toJson());

  // ==================== 自动刷新尝试 ====================

  static const _syncStateFile = 'sync_state.json';

  /// 最近一次冷启动自动拉取的时间；失败也保存，重启后继续限制重复请求。
  static Future<DateTime?> readLastAutomaticAttempt() async {
    final value = (await _readJson(_syncStateFile))['lastAutomaticAttemptAt'];
    return value is String ? DateTime.tryParse(value) : null;
  }

  static Future<void> saveLastAutomaticAttempt(DateTime at) =>
      _serialized(() async {
        final state = await _readJson(_syncStateFile);
        state['lastAutomaticAttemptAt'] = at.toIso8601String();
        await _writeJson(_syncStateFile, state);
      });

  // ==================== 历史 ====================

  static const _historyFile = 'history.json';

  static Future<void> appendReading(ElecRoom room, ElecReading reading) =>
      _serialized(() async {
        final all = await _readJson(_historyFile);
        final byDay = _asMap(all[room.key]);
        final day = _dayKey(reading.time);
        final list = List<Map<String, dynamic>>.from(
          (byDay[day] as List?)?.whereType<Map<String, dynamic>>() ?? const [],
        );
        list.add({'t': _timeKey(reading.time), 'kwh': reading.kwh});
        byDay[day] = list;
        all[room.key] = byDay;
        await _writeJson(_historyFile, all);
      });

  /// 某宿舍的全部记录，按时间升序。
  static Future<List<ElecReading>> readHistory(ElecRoom room) async {
    final all = await _readJson(_historyFile);
    final byDay = _asMap(all[room.key]);
    final readings = <ElecReading>[];
    for (final entry in byDay.entries) {
      final list = entry.value;
      if (list is! List) continue;
      for (final item in list) {
        if (item is! Map) continue;
        final time = _parse(entry.key, item['t']?.toString());
        final kwh = item['kwh'];
        if (time == null || kwh is! num) continue;
        readings.add(ElecReading(time: time, kwh: kwh.toDouble()));
      }
    }
    readings.sort((a, b) => a.time.compareTo(b.time));
    return readings;
  }

  /// 最近一条记录，首页冷启动先显示它。
  static Future<ElecReading?> latest(ElecRoom room) async {
    final history = await readHistory(room);
    return history.isEmpty ? null : history.last;
  }

  static Map<String, dynamic> _asMap(Object? value) =>
      value is Map<String, dynamic> ? Map.of(value) : <String, dynamic>{};

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _dayKey(DateTime t) =>
      '${t.year}-${_two(t.month)}-${_two(t.day)}';

  static String _timeKey(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

  static DateTime? _parse(String day, String? time) {
    if (time == null) return null;
    return DateTime.tryParse('$day $time');
  }
}
