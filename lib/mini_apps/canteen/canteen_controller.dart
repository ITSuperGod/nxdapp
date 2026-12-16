import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../core/logging/app_log.dart';
import 'canteen_api.dart';
import 'canteen_models.dart';
import 'canteen_store.dart';

/// 读取离线快照的函数签名。
typedef CanteenSnapshotReader = Future<CanteenSnapshot?> Function();

/// 写入离线快照的函数签名。
typedef CanteenSnapshotWriter = Future<void> Function(
  CanteenMeta meta,
  List<CanteenItem> items,
  int total,
);

/// 读取本机已评分的函数签名。
typedef CanteenRatingsReader = Future<Map<int, int>> Function();

/// 保存本机已评分的函数签名。
typedef CanteenRatingsWriter = Future<void> Function(Map<int, int> ratings);

/// 读取翻牌每日额度的函数签名。
typedef CanteenFlipQuotaReader = Future<CanteenFlipQuota?> Function();

/// 保存翻牌每日额度的函数签名。
typedef CanteenFlipQuotaWriter = Future<void> Function(CanteenFlipQuota quota);

/// 「吃什么」小程序的页面状态：列表、分层筛选、搜索、排序、评分、评论与翻牌。
class CanteenController extends ChangeNotifier {
  /// 创建控制器；测试可注入网关、本地存储回调、随机数、时间与搜索防抖时长。
  CanteenController({
    CanteenGateway? gateway,
    CanteenSnapshotReader? readSnapshot,
    CanteenSnapshotWriter? writeSnapshot,
    CanteenRatingsReader? readRatings,
    CanteenRatingsWriter? writeRatings,
    CanteenFlipQuotaReader? readFlipQuota,
    CanteenFlipQuotaWriter? writeFlipQuota,
    Random? random,
    DateTime Function()? now,
    this.searchDebounce = const Duration(milliseconds: 320),
  }) : _gateway = gateway ?? CanteenApi(),
       _ownsGateway = gateway == null,
       _readSnapshot = readSnapshot ?? CanteenStore.readSnapshot,
       _writeSnapshot = writeSnapshot ?? _defaultWriteSnapshot,
       _readRatings = readRatings ?? CanteenStore.readSavedRatings,
       _writeRatings = writeRatings ?? CanteenStore.saveSavedRatings,
       _readFlipQuota = readFlipQuota ?? CanteenStore.readFlipQuota,
       _writeFlipQuota = writeFlipQuota ?? CanteenStore.saveFlipQuota,
       _random = random ?? Random(),
       _now = now ?? DateTime.now;

  static final _log = AppLog.logger('canteen.controller');

  static Future<void> _defaultWriteSnapshot(
    CanteenMeta meta,
    List<CanteenItem> items,
    int total,
  ) => CanteenStore.saveSnapshot(meta, items, total);

  final CanteenGateway _gateway;
  final bool _ownsGateway;
  final CanteenSnapshotReader _readSnapshot;
  final CanteenSnapshotWriter _writeSnapshot;
  final CanteenRatingsReader _readRatings;
  final CanteenRatingsWriter _writeRatings;
  final CanteenFlipQuotaReader _readFlipQuota;
  final CanteenFlipQuotaWriter _writeFlipQuota;
  final Random _random;
  final DateTime Function() _now;

  /// 搜索输入的防抖时长；设为 [Duration.zero] 可立即请求。
  final Duration searchDebounce;

  CanteenMeta? _meta;
  String? _metaError;
  List<CanteenItem> _items = const [];
  int _total = 0;
  bool _loading = false;
  String? _error;
  String _query = '';
  String _area = '';
  String _spot = '';
  CanteenSort _sort = CanteenSort.defaultOrder;
  Map<int, int> _savedRatings = const {};
  bool _ratingBusy = false;
  bool _commentBusy = false;
  int? _flipItemId;
  int? _lastFlipItemId;
  int _flipResetVersion = 0;
  String _flipDay = '';
  int _flipCount = 0;
  int _listSeq = 0;
  bool _started = false;
  Future<void>? _starting;
  Future<void>? _refreshing;
  Timer? _searchTimer;
  bool _disposed = false;

  /// 地点目录与上传限制；首次加载或尚未成功时为 `null`。
  CanteenMeta? get meta => _meta;

  /// 当前筛选与排序下的食堂列表。
  List<CanteenItem> get items => _items;

  /// 当前匹配的食堂总数。
  int get total => _total;

  /// 是否正在请求列表。
  bool get loading => _loading;

  /// 最近一次列表请求失败的中文提示；成功后清空。
  String? get error => _error;

  /// 最近一次地点目录请求失败的中文提示；成功后清空。
  String? get metaError => _metaError;

  /// 当前搜索关键词（已去除首尾空白）。
  String get query => _query;

  /// 当前筛选的一级区域；空字符串表示不限地点。
  String get area => _area;

  /// 当前筛选的二级地点；空字符串表示整个区域或不限。
  String get spot => _spot;

  /// 当前排序方式。
  CanteenSort get sort => _sort;

  /// 本机已评分的食堂编号与星级；修改评分时会作为 `previous` 提交。
  Map<int, int> get savedRatings => Map.unmodifiable(_savedRatings);

  /// 是否正在提交评分。
  bool get ratingBusy => _ratingBusy;

  /// 是否正在发布评论。
  bool get commentBusy => _commentBusy;

  /// 当前翻牌展示的食堂编号。
  int? get flipItemId => _flipItemId;

  /// 上一次翻到的食堂编号，用于避免连续翻到同一家。
  int? get lastFlipItemId => _lastFlipItemId;

  /// 筛选、排序变化时递增，用于让翻牌卡片重置回正面。
  int get flipResetVersion => _flipResetVersion;

  /// 今天剩余的翻牌次数；跨天后自动恢复为 [kCanteenDailyFlipLimit]。
  int get flipRemaining {
    _syncFlipDay();
    return max(0, kCanteenDailyFlipLimit - _flipCount);
  }

  /// 今天的翻牌次数是否已用完。
  bool get flipLimitReached => flipRemaining == 0;

  /// 是否启用了搜索或地点筛选。
  bool get hasActiveFilters => _query.isNotEmpty || _area.isNotEmpty;

  /// 当前地点筛选的展示文字。
  String get locationLabel {
    if (_area.isEmpty) return '全部地点';
    return _spot.isEmpty ? _area : '$_area · $_spot';
  }

  /// 按编号查找当前列表中的食堂。
  CanteenItem? itemById(int id) {
    for (final item in _items) {
      if (item.id == id) return item;
    }
    return null;
  }

  /// 查询本机对某家食堂的已评分；没有则返回 `null`。
  int? ratingOf(int id) => _savedRatings[id];

  /// 幂等启动：先读本地缓存与已评分，再联网刷新一次。
  Future<void> ensureStarted() {
    if (_started) return _starting ?? Future<void>.value();
    _started = true;
    return _starting = _start();
  }

  Future<void> _start() async {
    _loading = true;
    _notify();
    CanteenSnapshot? snapshot;
    var ratings = const <int, int>{};
    try {
      final results = await Future.wait<Object?>([
        _readSnapshot(),
        _readRatings(),
      ]);
      snapshot = results[0] as CanteenSnapshot?;
      ratings = results[1] as Map<int, int>;
    } catch (error, stackTrace) {
      _log.warning(
        'start.cache_failed',
        error: error,
        stackTrace: stackTrace,
        errorKind: AppLog.errorKindFor(error),
      );
    }
    CanteenFlipQuota? quota;
    try {
      quota = await _readFlipQuota();
    } catch (error, stackTrace) {
      _log.warning(
        'flip_quota.read_failed',
        error: error,
        stackTrace: stackTrace,
        errorKind: AppLog.errorKindFor(error),
      );
    }
    if (_disposed) return;
    _savedRatings = Map.unmodifiable(ratings);
    if (quota != null) {
      _flipDay = quota.day;
      _flipCount = quota.count;
      _syncFlipDay();
    }
    if (snapshot != null) {
      _meta ??= snapshot.meta;
      if (_items.isEmpty) {
        _items = List.unmodifiable(snapshot.items);
        _total = snapshot.total;
      }
    }
    _notify();
    await refresh();
  }

  /// 刷新地点目录与当前筛选下的列表；并发调用合流到同一次请求。
  Future<void> refresh() {
    final current = _refreshing;
    if (current != null) return current;
    final task = _runRefresh();
    _refreshing = task;
    return task.whenComplete(() {
      if (identical(_refreshing, task)) _refreshing = null;
    });
  }

  Future<void> _runRefresh() => _log.operation(
    'refresh',
    () async {
      await Future.wait<void>([_loadMeta(), _loadList()]);
    },
    fields: {'filtered': hasActiveFilters},
    outcomeForResult: (_) {
      if (_error != null) return _items.isNotEmpty ? 'stale' : 'failed';
      if (_metaError != null) return 'partial';
      return 'ok';
    },
  );

  /// 确保地点目录已加载；失败时抛出可直接展示的 [CanteenException]。
  Future<CanteenMeta> ensureMeta() async {
    final current = _meta;
    if (current != null) return current;
    if (await _loadMeta()) return _meta!;
    throw CanteenException(_metaError ?? '地点信息加载失败，请稍后重试');
  }

  Future<bool> _loadMeta() async {
    try {
      final meta = await _gateway.fetchMeta();
      if (_disposed) return false;
      _meta = meta;
      _metaError = null;
      _notify();
      await _saveSnapshotIfDefault();
      return true;
    } on CanteenException catch (error) {
      if (_disposed) return false;
      _metaError = error.message;
      _log.warning('meta.failed', fields: {'status': error.statusCode});
      return false;
    } catch (error, stackTrace) {
      if (_disposed) return false;
      _metaError = '地点信息加载失败，请稍后重试';
      _log.warning(
        'meta.failed',
        error: error,
        stackTrace: stackTrace,
        errorKind: AppLog.errorKindFor(error),
      );
      return false;
    }
  }

  Future<void> _loadList() async {
    final seq = ++_listSeq;
    final requestQuery = _query;
    final requestArea = _area;
    final requestSpot = _spot;
    final requestSort = _sort;
    _loading = true;
    _error = null;
    _notify();
    try {
      final result = await _gateway.fetchList(
        query: requestQuery,
        area: requestArea,
        spot: requestSpot,
        sort: requestSort,
      );
      if (_disposed || seq != _listSeq) return;
      _items = List.unmodifiable(result.items);
      _total = result.total;
      _loading = false;
      _error = null;
      if (_flipItemId != null && itemById(_flipItemId!) == null) {
        _flipItemId = null;
        _flipResetVersion++;
      }
      if (_lastFlipItemId != null && itemById(_lastFlipItemId!) == null) {
        _lastFlipItemId = null;
      }
      _notify();
      await _saveSnapshotIfDefault();
    } on CanteenException catch (error) {
      if (_disposed || seq != _listSeq) return;
      _loading = false;
      _error = error.message;
      _log.warning('list.failed', fields: {'status': error.statusCode});
      _notify();
    } catch (error, stackTrace) {
      if (_disposed || seq != _listSeq) return;
      _loading = false;
      _error = '加载失败，请稍后重试';
      _log.warning(
        'list.failed',
        error: error,
        stackTrace: stackTrace,
        errorKind: AppLog.errorKindFor(error),
      );
      _notify();
    }
  }

  Future<void> _saveSnapshotIfDefault() async {
    if (_query.isNotEmpty || _area.isNotEmpty || _spot.isNotEmpty) return;
    if (_sort != CanteenSort.defaultOrder) return;
    final meta = _meta;
    if (meta == null || _error != null || _loading) return;
    try {
      await _writeSnapshot(meta, _items, _total);
    } catch (error, stackTrace) {
      _log.warning(
        'cache.write_failed',
        error: error,
        stackTrace: stackTrace,
        errorKind: AppLog.errorKindFor(error),
      );
    }
  }

  void _resetFlipForFilterChange() {
    _flipItemId = null;
    _lastFlipItemId = null;
    _flipResetVersion++;
  }

  /// 更新搜索关键词；非空时防抖后再请求列表。
  Future<void> setQuery(String value) {
    final next = value.trim();
    _searchTimer?.cancel();
    _searchTimer = null;
    if (next == _query) return Future<void>.value();
    _query = next;
    _resetFlipForFilterChange();
    _notify();
    if (searchDebounce <= Duration.zero) return _loadList();
    _searchTimer = Timer(searchDebounce, () {
      _searchTimer = null;
      if (_disposed) return;
      unawaited(_loadList());
    });
    return Future<void>.value();
  }

  /// 立即清空搜索关键词并刷新列表。
  Future<void> clearQuery() {
    _searchTimer?.cancel();
    _searchTimer = null;
    if (_query.isEmpty) return Future<void>.value();
    _query = '';
    _resetFlipForFilterChange();
    _notify();
    return _loadList();
  }

  /// 设置地点筛选；[area] 为空表示不限地点。
  Future<void> setLocation(String area, String spot) {
    final nextArea = area.trim();
    final nextSpot = nextArea.isEmpty ? '' : spot.trim();
    if (nextArea == _area && nextSpot == _spot) return Future<void>.value();
    _area = nextArea;
    _spot = nextSpot;
    _resetFlipForFilterChange();
    _notify();
    return _loadList();
  }

  /// 清除搜索与地点筛选，并恢复为推荐排序。
  Future<void> clearFilters() {
    _searchTimer?.cancel();
    _searchTimer = null;
    if (_query.isEmpty &&
        _area.isEmpty &&
        _spot.isEmpty &&
        _sort == CanteenSort.defaultOrder) {
      return Future<void>.value();
    }
    _query = '';
    _area = '';
    _spot = '';
    _sort = CanteenSort.defaultOrder;
    _resetFlipForFilterChange();
    _notify();
    return _loadList();
  }

  /// 切换排序方式并刷新列表。
  Future<void> setSort(CanteenSort sort) {
    if (sort == _sort) return Future<void>.value();
    _sort = sort;
    _resetFlipForFilterChange();
    _notify();
    return _loadList();
  }

  /// 从当前列表随机翻出一家食堂，尽量不与上一次重复。
  ///
  /// 每天最多成功翻 [kCanteenDailyFlipLimit] 次；候选不足四家时仍可在额度内
  /// 重复抽到已有食堂。额度用完或列表为空时返回 `null`，且不消耗次数。
  CanteenItem? pickFlipItem() {
    _syncFlipDay();
    if (_items.isEmpty) return null;
    if (_flipCount >= kCanteenDailyFlipLimit) return null;
    final picked = canteenPickRandomCanteen(
      _items,
      lastId: _lastFlipItemId,
      random: _random,
    );
    if (picked == null) return null;
    _flipItemId = picked.id;
    _lastFlipItemId = picked.id;
    _flipCount++;
    unawaited(
      _persistFlipQuota(CanteenFlipQuota(day: _flipDay, count: _flipCount)),
    );
    _notify();
    return picked;
  }

  void _syncFlipDay() {
    final today = canteenFlipDayKey(_now());
    if (_flipDay == today) return;
    _flipDay = today;
    _flipCount = 0;
  }

  Future<void> _persistFlipQuota(CanteenFlipQuota quota) async {
    try {
      await _writeFlipQuota(quota);
    } catch (error, stackTrace) {
      _log.warning(
        'flip_quota.write_failed',
        error: error,
        stackTrace: stackTrace,
        errorKind: AppLog.errorKindFor(error),
      );
    }
  }

  /// 提交匿名评分；修改时自动带上本机上一次评分作为 `previous`。
  Future<void> rate(int id, int score) => _log.operation(
    'rate',
    () async {
      if (score < 1 || score > 5) {
        throw const CanteenException('评分必须为 1 到 5 星');
      }
      if (_ratingBusy) return;
      _ratingBusy = true;
      _notify();
      try {
        final previous = _savedRatings[id];
        final result = await _gateway.rate(
          id: id,
          score: score,
          previous: previous,
        );
        if (_disposed) return;
        final index = _items.indexWhere((item) => item.id == id);
        if (index >= 0) {
          final updated = _items[index].copyWith(rating: result.rating);
          _items = List.unmodifiable([..._items]..[index] = updated);
        }
        _savedRatings = Map.unmodifiable({..._savedRatings, id: score});
        try {
          await _writeRatings(Map.of(_savedRatings));
        } catch (error, stackTrace) {
          _log.warning(
            'ratings.write_failed',
            error: error,
            stackTrace: stackTrace,
            errorKind: AppLog.errorKindFor(error),
          );
        }
        await _saveSnapshotIfDefault();
      } on CanteenException {
        rethrow;
      } catch (error, stackTrace) {
        _log.warning(
          'rate.failed',
          error: error,
          stackTrace: stackTrace,
          errorKind: AppLog.errorKindFor(error),
        );
        throw const CanteenException('评分失败，请稍后重试');
      } finally {
        _ratingBusy = false;
        _notify();
      }
    },
    fields: {'score': score},
    outcomeForResult: (_) => 'ok',
  );

  /// 发布匿名评论，成功后把新评论放到当前食堂评论列表最前面。
  Future<void> addComment(int id, String text) =>
      _log.operation('comment.add', () async {
        final trimmed = text.trim();
        if (trimmed.isEmpty) throw const CanteenException('请先写点评论内容');
        if (_commentBusy) return;
        _commentBusy = true;
        _notify();
        try {
          final result = await _gateway.addComment(id: id, text: trimmed);
          if (_disposed) return;
          final index = _items.indexWhere((item) => item.id == id);
          if (index >= 0) {
            final comments = [
              result.comment,
              for (final existing in _items[index].comments)
                if (existing.id != result.comment.id) existing,
            ];
            final updated = _items[index].copyWith(
              comments: List.unmodifiable(comments),
            );
            _items = List.unmodifiable([..._items]..[index] = updated);
          }
          await _saveSnapshotIfDefault();
        } on CanteenException {
          rethrow;
        } catch (error, stackTrace) {
          _log.warning(
            'comment.failed',
            error: error,
            stackTrace: stackTrace,
            errorKind: AppLog.errorKindFor(error),
          );
          throw const CanteenException('评论发布失败，请稍后重试');
        } finally {
          _commentBusy = false;
          _notify();
        }
      }, outcomeForResult: (_) => 'ok');

  /// 匿名提交新食堂，返回服务端回执；成功后由页面触发刷新。
  Future<CanteenReceipt> submit({
    required String name,
    required String area,
    required String spot,
    required String description,
    required List<CanteenUploadFile> photos,
    CanteenUploadFile? qr,
  }) => _log.operation(
    'submit',
    () async {
      try {
        return await _gateway.submit(
          name: name,
          area: area,
          spot: spot,
          description: description,
          photos: photos,
          qr: qr,
        );
      } on CanteenException {
        rethrow;
      } catch (error, stackTrace) {
        _log.warning(
          'submit.failed',
          error: error,
          stackTrace: stackTrace,
          errorKind: AppLog.errorKindFor(error),
        );
        throw const CanteenException('提交失败，请稍后重试');
      }
    },
    fields: {'photo_count': photos.length, 'has_qr': qr != null},
    outcomeForResult: (_) => 'ok',
  );

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _searchTimer?.cancel();
    _searchTimer = null;
    _listSeq++;
    if (_ownsGateway) _gateway.close();
    super.dispose();
  }
}
