import 'dart:convert';
import 'dart:io';

import '../../core/app_directories.dart';
import '../../core/logging/app_log.dart';
import 'academic_rank_history.dart';

/// 排名历史与折线图开关的本地存储：`academic/rank_history.json`。
///
/// 读写失败时退化成「没有存储」，不阻塞学业概览刷新。
class AcademicRankStore {
  AcademicRankStore._();
  static final _log = AppLog.logger('academic.rank_store');

  static const _file = 'rank_history.json';

  static Future<File?> _resolve() async {
    try {
      final base = await AppDirectories.applicationDocuments();
      final dir = Directory('${base.path}${Platform.pathSeparator}academic');
      if (!await dir.exists()) await dir.create(recursive: true);
      return File('${dir.path}${Platform.pathSeparator}$_file');
    } catch (error) {
      _log.debug(
        'storage.unavailable',
        fields: {'error_type': error.runtimeType.toString()},
      );
      return null;
    }
  }

  static Future<AcademicRankHistoryData?> read() => _log.inSpan(() async {
    try {
      final file = await _resolve();
      if (file == null || !await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('排名历史顶层不是对象');
      }
      return AcademicRankHistoryData.fromJson(decoded);
    } catch (error, stackTrace) {
      _log.warning('rank.read_failed', error: error, stackTrace: stackTrace);
      return null;
    }
  });

  static Future<void> save(AcademicRankHistoryData data) => _log.inSpan(
    () async {
      final file = await _resolve();
      if (file == null) return;
      try {
        await file.writeAsString(jsonEncode(data.toJson()), flush: true);
      } catch (error, stackTrace) {
        _log.warning('rank.write_failed', error: error, stackTrace: stackTrace);
      }
    },
  );
}
