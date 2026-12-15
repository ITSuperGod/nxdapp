import 'dart:convert';
import 'dart:io';

import '../../core/app_directories.dart';
import '../../core/logging/app_log.dart';
import '../../core/refresh/silent_refresh.dart';
import 'academic_plan_models.dart';

/// 培养计划的本地缓存：应用文档目录下的 `academic_plan/plan.json`。
class AcademicPlanStore {
  AcademicPlanStore._();
  static final _log = AppLog.logger('academic_plan.store');

  static const _file = 'plan.json';

  static Future<File?> _resolve() async {
    try {
      final base = await AppDirectories.applicationDocuments();
      final dir = Directory(
        '${base.path}${Platform.pathSeparator}academic_plan',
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

  static Future<AcademicPlan?> read() => _log.inSpan(() async {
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
      final plan = AcademicPlan.fromJson(decoded, fetchedAt: fetchedAt);
      if (plan.planId.isEmpty) return null;
      return plan;
    } catch (error, stackTrace) {
      _log.warning('cache.read_failed', error: error, stackTrace: stackTrace);
      return null;
    }
  });

  static Future<void> save(AcademicPlan plan) => _log.inSpan(() async {
    final file = await _resolve();
    if (file == null) {
      SilentRefresh.degradeCurrent(reason: 'storage_unavailable');
      AppLog.reportOutcome('degraded', reason: 'storage_unavailable');
      return;
    }
    try {
      await file.writeAsString(jsonEncode(plan.toJson()), flush: true);
    } catch (error, stackTrace) {
      SilentRefresh.degradeCurrent(reason: 'cache_write_failed');
      AppLog.reportOutcome('degraded', reason: 'cache_write_failed');
      _log.warning('cache.write_failed', error: error, stackTrace: stackTrace);
    }
  });
}
