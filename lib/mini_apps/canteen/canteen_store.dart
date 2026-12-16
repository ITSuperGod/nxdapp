import 'dart:convert';
import 'dart:io';

import '../../core/app_directories.dart';
import '../../core/logging/app_log.dart';
import 'canteen_models.dart';

/// 食堂离线快照：保存最近一次成功获取的默认列表、地点目录与本机评分。
class CanteenSnapshot {
  /// 创建快照。
  const CanteenSnapshot({
    required this.meta,
    required this.items,
    required this.total,
    required this.savedAt,
  });

  /// 从缓存 JSON 解析；格式不合法时抛出 [FormatException]。
  factory CanteenSnapshot.fromJson(Map<String, dynamic> json) {
    final metaMap = canteenJsonMap(json['meta']);
    final items = <CanteenItem>[];
    for (final raw in canteenJsonList(json['items'])) {
      final map = canteenJsonMap(raw);
      if (map != null) items.add(CanteenItem.fromJson(map));
    }
    final savedAt = canteenJsonInt(json['savedAt']);
    return CanteenSnapshot(
      meta: metaMap == null ? null : CanteenMeta.fromJson(metaMap),
      items: items,
      total: (json['total'] is num)
          ? canteenJsonInt(json['total'])
          : items.length,
      savedAt: DateTime.fromMillisecondsSinceEpoch(savedAt),
    );
  }

  /// 缓存的地点目录与上传限制。
  final CanteenMeta? meta;

  /// 缓存的食堂列表。
  final List<CanteenItem> items;

  /// 缓存时的总数。
  final int total;

  /// 缓存写入时间。
  final DateTime savedAt;

  /// 序列化为缓存 JSON。
  Map<String, dynamic> toJson() => {
    'version': 1,
    'savedAt': savedAt.millisecondsSinceEpoch,
    'meta': meta?.toJson(),
    'total': total,
    'items': [for (final item in items) item.toJson()],
  };
}

/// 食堂本地存储：应用文档目录下的 `canteen/cache.json`、`ratings.json` 与
/// `flip_quota.json`。
///
/// 所有读写都包在 `try/catch` 中，失败时退化成「没有存储」，不影响页面使用。
class CanteenStore {
  CanteenStore._();

  static final _log = AppLog.logger('canteen.store');

  static const _cacheFile = 'cache.json';
  static const _ratingsFile = 'ratings.json';
  static const _flipQuotaFile = 'flip_quota.json';

  static Future<File?> _resolve(String name) async {
    try {
      final base = await AppDirectories.applicationDocuments();
      final dir = Directory('${base.path}${Platform.pathSeparator}canteen');
      if (!await dir.exists()) await dir.create(recursive: true);
      return File('${dir.path}${Platform.pathSeparator}$name');
    } catch (error) {
      _log.debug(
        'storage.unavailable',
        fields: {'error_type': error.runtimeType.toString()},
      );
      // widget 测试等没有平台通道的环境，退化成「没有存储」。
      return null;
    }
  }

  /// 读取离线快照；不存在或损坏时返回 `null`。
  static Future<CanteenSnapshot?> readSnapshot() => _log.inSpan(() async {
    try {
      final file = await _resolve(_cacheFile);
      if (file == null || !await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) throw const FormatException('缓存顶层不是对象');
      return CanteenSnapshot.fromJson(canteenJsonMap(decoded)!);
    } catch (error, stackTrace) {
      _log.warning(
        'cache.read_failed',
        error: error,
        stackTrace: stackTrace,
        errorKind: AppLog.errorKindFor(error),
      );
      return null;
    }
  });

  /// 写入默认列表与地点目录的离线快照。
  static Future<void> saveSnapshot(
    CanteenMeta meta,
    List<CanteenItem> items,
    int total,
  ) => _log.inSpan(() async {
    final file = await _resolve(_cacheFile);
    if (file == null) {
      AppLog.reportOutcome('degraded', reason: 'storage_unavailable');
      return;
    }
    try {
      final snapshot = CanteenSnapshot(
        meta: meta,
        items: items,
        total: total,
        savedAt: DateTime.now(),
      );
      await file.writeAsString(jsonEncode(snapshot.toJson()), flush: true);
    } catch (error, stackTrace) {
      AppLog.reportOutcome('degraded', reason: 'cache_write_failed');
      _log.warning(
        'cache.write_failed',
        error: error,
        stackTrace: stackTrace,
        errorKind: AppLog.errorKindFor(error),
      );
    }
  });

  /// 读取本机已评分映射（食堂编号 → 星级）；不存在或损坏时返回空映射。
  static Future<Map<int, int>> readSavedRatings() => _log.inSpan(() async {
    try {
      final file = await _resolve(_ratingsFile);
      if (file == null || !await file.exists()) return <int, int>{};
      return canteenParseSavedRatings(jsonDecode(await file.readAsString()));
    } catch (error, stackTrace) {
      _log.warning(
        'ratings.read_failed',
        error: error,
        stackTrace: stackTrace,
        errorKind: AppLog.errorKindFor(error),
      );
      return <int, int>{};
    }
  });

  /// 保存本机已评分映射，修改评分时用于向服务端提交 `previous`。
  static Future<void> saveSavedRatings(Map<int, int> ratings) =>
      _log.inSpan(() async {
        final file = await _resolve(_ratingsFile);
        if (file == null) {
          AppLog.reportOutcome('degraded', reason: 'storage_unavailable');
          return;
        }
        try {
          final encoded = <String, int>{
            for (final entry in ratings.entries) '${entry.key}': entry.value,
          };
          await file.writeAsString(jsonEncode(encoded), flush: true);
        } catch (error, stackTrace) {
          AppLog.reportOutcome('degraded', reason: 'ratings_write_failed');
          _log.warning(
            'ratings.write_failed',
            error: error,
            stackTrace: stackTrace,
            errorKind: AppLog.errorKindFor(error),
          );
        }
      });

  /// 读取翻牌每日额度；不存在、损坏或存储不可用时返回 `null`。
  static Future<CanteenFlipQuota?> readFlipQuota() => _log.inSpan(() async {
    try {
      final file = await _resolve(_flipQuotaFile);
      if (file == null || !await file.exists()) return null;
      return canteenParseFlipQuota(jsonDecode(await file.readAsString()));
    } catch (error, stackTrace) {
      _log.warning(
        'flip_quota.read_failed',
        error: error,
        stackTrace: stackTrace,
        errorKind: AppLog.errorKindFor(error),
      );
      return null;
    }
  });

  /// 保存翻牌每日额度，下次启动时恢复当天已翻次数。
  static Future<void> saveFlipQuota(CanteenFlipQuota quota) =>
      _log.inSpan(() async {
        try {
          final file = await _resolve(_flipQuotaFile);
          if (file == null) {
            AppLog.reportOutcome('degraded', reason: 'storage_unavailable');
            return;
          }
          await file.writeAsString(jsonEncode(quota.toJson()), flush: true);
        } catch (error, stackTrace) {
          AppLog.reportOutcome('degraded', reason: 'flip_quota_write_failed');
          _log.warning(
            'flip_quota.write_failed',
            error: error,
            stackTrace: stackTrace,
            errorKind: AppLog.errorKindFor(error),
          );
        }
      });
}
