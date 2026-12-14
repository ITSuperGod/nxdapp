import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../app_directories.dart';
import '../logging/app_log.dart';

/// 上次成功检查更新的时间，存在应用支持目录的 `settings/update.json`。
///
/// 只记录时间戳，不记录查询结果；文件损坏或没有平台通道时退化成「没检查过」，
/// 最多让下一次启动多查一次。
class AppUpdateStore {
  AppUpdateStore({@visibleForTesting Future<File?> Function()? file})
    : _fileProvider = file ?? _defaultFile;

  static final _log = AppLog.logger('core.update.store');

  static const _fileName = 'update.json';

  final Future<File?> Function() _fileProvider;

  /// 上次检查成功的时间；null 表示没记录或记录损坏。
  DateTime? lastCheckedAt;

  Future<void>? _loading;

  /// 冷启动读一次；之后 [recordCheck] 直接写内存并落盘。
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final file = await _fileProvider();
    if (file == null || !await file.exists()) return;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return;
      lastCheckedAt = DateTime.tryParse('${decoded['lastCheckedAt'] ?? ''}')
          ?.toLocal();
    } catch (error, stackTrace) {
      _log.warning('load_failed', error: error, stackTrace: stackTrace);
    }
  }

  /// 记录一次成功检查；写盘失败只影响下次启动的自动检查频率。
  Future<void> recordCheck(DateTime time) async {
    lastCheckedAt = time;
    final file = await _fileProvider();
    if (file == null) return;
    try {
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(
        jsonEncode({'lastCheckedAt': time.toUtc().toIso8601String()}),
        flush: true,
      );
      if (await file.exists()) await file.delete();
      await temporary.rename(file.path);
    } catch (error, stackTrace) {
      _log.warning('save_failed', error: error, stackTrace: stackTrace);
    }
  }

  static Future<File?> _defaultFile() async {
    try {
      final base = await AppDirectories.applicationSupport();
      final dir = Directory('${base.path}${Platform.pathSeparator}settings');
      if (!await dir.exists()) await dir.create(recursive: true);
      return File('${dir.path}${Platform.pathSeparator}$_fileName');
    } catch (error, stackTrace) {
      _log.debug(
        'storage.unavailable',
        fields: {'error_type': error.runtimeType.toString()},
        error: error,
        stackTrace: stackTrace,
      );
      // widget 测试等没有平台通道的环境，退化成「没有存储」。
      return null;
    }
  }
}
