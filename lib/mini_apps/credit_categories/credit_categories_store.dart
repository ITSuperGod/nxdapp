import 'dart:convert';
import 'dart:io';

import '../../core/app_directories.dart';
import '../../core/logging/app_log.dart';
import '../../core/refresh/silent_refresh.dart';
import 'credit_categories_models.dart';

/// 学分分类的本地缓存：应用文档目录下的 `credit_categories/overview.json`。
class CreditCategoriesStore {
  CreditCategoriesStore._();
  static final _log = AppLog.logger('credit_categories.store');

  static const _file = 'overview.json';

  static Future<File?> _resolve() async {
    try {
      final base = await AppDirectories.applicationDocuments();
      final dir = Directory(
        '${base.path}${Platform.pathSeparator}credit_categories',
      );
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

  static Future<CreditCategoriesOverview?> read() => _log.inSpan(() async {
    try {
      final file = await _resolve();
      if (file == null || !await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('缓存顶层不是对象');
      }
      final fetchedAt = DateTime.tryParse(
        decoded['fetchedAt']?.toString() ?? '',
      );
      if (fetchedAt == null) return null;
      final overview = CreditCategoriesOverview.fromJson(
        decoded,
        fetchedAt: fetchedAt,
      );
      if (overview.root == null) return null;
      return overview;
    } catch (error, stackTrace) {
      _log.warning('cache.read_failed', error: error, stackTrace: stackTrace);
      return null;
    }
  });

  static Future<void> save(CreditCategoriesOverview overview) =>
      _log.inSpan(() async {
        final file = await _resolve();
        if (file == null) {
          SilentRefresh.degradeCurrent(reason: 'storage_unavailable');
          AppLog.reportOutcome('degraded', reason: 'storage_unavailable');
          return;
        }
        try {
          await file.writeAsString(jsonEncode(overview.toJson()), flush: true);
        } catch (error, stackTrace) {
          SilentRefresh.degradeCurrent(reason: 'cache_write_failed');
          AppLog.reportOutcome('degraded', reason: 'cache_write_failed');
          _log.warning(
            'cache.write_failed',
            error: error,
            stackTrace: stackTrace,
          );
        }
      });
}
