import 'package:flutter/foundation.dart';

import '../../core/auth/portal_credential_store.dart';
import '../../core/auth/portal_exceptions.dart';
import '../../core/refresh/silent_refresh.dart';
import 'campus_card_api.dart';
import 'campus_card_models.dart';

/// 一卡通（校园卡）页面的状态：卡列表、选中卡余额与消费流水。
///
/// 卡号、姓名与流水只用内存保存，不落盘；页面关闭后可以重新拉取。
class CampusCardController extends ChangeNotifier {
  CampusCardController._({
    required this._bindingCheck,
    required this._fetchCards,
    required this._fetchDetail,
    required this._fetchTurnover,
    required this._now,
  });

  /// 注入合成接口，验证绑定、切卡、分页与刷新生命周期。
  @visibleForTesting
  factory CampusCardController.forTesting({
    required Future<bool> Function() bindingCheck,
    required Future<List<CampusCard>> Function() fetchCards,
    required Future<CampusCardDetail> Function(CampusCard card) fetchDetail,
    required Future<CampusTurnoverPage> Function(
      String account,
      int current,
      int size,
    )
    fetchTurnover,
    DateTime Function()? now,
  }) => CampusCardController._(
    bindingCheck: bindingCheck,
    fetchCards: fetchCards,
    fetchDetail: fetchDetail,
    fetchTurnover: fetchTurnover,
    now: now ?? DateTime.now,
  );

  static final CampusCardController instance = CampusCardController._(
    bindingCheck: _readPortalBound,
    fetchCards: CampusCardApi.fetchCards,
    fetchDetail: (card) =>
        CampusCardApi.fetchCardDetail(card.account, fallback: card),
    fetchTurnover: (account, current, size) => CampusCardApi.fetchTurnover(
      account: account,
      current: current,
      size: size,
    ),
    now: DateTime.now,
  );

  static const pageSize = 20;

  static Future<bool> _readPortalBound() async =>
      await PortalCredentialStore.read() != null;

  final Future<bool> Function() _bindingCheck;
  final Future<List<CampusCard>> Function() _fetchCards;
  final Future<CampusCardDetail> Function(CampusCard card) _fetchDetail;
  final Future<CampusTurnoverPage> Function(
    String account,
    int current,
    int size,
  )
  _fetchTurnover;
  final DateTime Function() _now;

  bool _portalBound = true;
  bool _loading = false;
  bool _manualRefreshing = false;
  bool _loadingMore = false;
  bool _loaded = false;
  bool _started = false;
  Future<void>? _starting;
  String? _error;
  DateTime? _fetchedAt;
  List<CampusCard> _cards = const [];
  String? _selectedAccount;
  CampusCardDetail? _detail;
  List<CampusTurnoverRecord> _records = const [];
  int _currentPage = 0;
  int _totalPages = 0;
  int _total = 0;
  int _bindingRevision = 0;
  Future<void>? _refreshing;
  int? _refreshingRevision;
  Future<void>? _loadingMoreFuture;
  String? _loadingMoreAccount;
  int? _loadingMoreRevision;

  bool get portalBound => _portalBound;
  bool get loading => _loading;
  bool get manualRefreshing => _manualRefreshing;
  bool get loadingMore => _loadingMore;

  /// 是否至少成功拉取过一次卡列表（用于区分初次加载与确实没有卡）。
  bool get loaded => _loaded;
  String? get error => _error;

  /// 最近一次成功拉取详情与第一页流水的时间。
  DateTime? get fetchedAt => _fetchedAt;
  List<CampusCard> get cards => _cards;
  String? get selectedAccount => _selectedAccount;
  CampusCardDetail? get detail => _detail;
  List<CampusTurnoverRecord> get records => _records;
  int get total => _total;

  /// 当前是否还有下一页流水。
  bool get hasMore => _totalPages > 0 && _currentPage < _totalPages;

  CampusCard? get selectedCard {
    final account = _selectedAccount;
    if (account == null) return null;
    for (final card in _cards) {
      if (card.account == account) return card;
    }
    return null;
  }

  /// 本月消费/充值统计，仅基于当前已加载的流水汇总。
  CampusMonthStats get monthStats =>
      CampusMonthStats.fromRecords(_records, now: _now());

  /// 进入页面时读门户绑定状态；已绑定则自动拉一次。
  Future<void> ensureStarted() {
    if (_started) return _starting ?? Future.value();
    _started = true;
    return _starting = _start();
  }

  Future<void> _start() async {
    final revision = _bindingRevision;
    final bound = await _bindingCheck();
    if (revision != _bindingRevision) return;
    _portalBound = bound;
    notifyListeners();
    if (!bound) return;
    await _refresh(knownBinding: bound);
  }

  /// 更新门户绑定状态；解绑清空内存中的卡与流水，重绑后立即刷新。
  Future<void> onPortalBindingChanged(bool bound) async {
    final revision = ++_bindingRevision;
    _portalBound = bound;
    _error = null;
    if (!bound) {
      _cards = const [];
      _selectedAccount = null;
      _detail = null;
      _fetchedAt = null;
      _records = const [];
      _currentPage = 0;
      _totalPages = 0;
      _total = 0;
      _loading = false;
      _loaded = false;
      _manualRefreshing = false;
      _loadingMore = false;
    }
    _started = true;
    notifyListeners();
    if (!bound) return;
    if (_refreshing case final refreshing?) await refreshing;
    if (revision != _bindingRevision) return;
    await _refresh(knownBinding: bound);
  }

  /// 手动刷新卡列表、余额与第一页流水；并发调用共用同一次请求。
  Future<void> refresh() => _refresh(userInitiated: true);

  Future<void> _refresh({bool? knownBinding, bool userInitiated = false}) {
    final current = _refreshing;
    if (current != null) {
      // 同一代次并发调用共用同一次请求；换绑后旧请求已失效，
      // 必须等它结束再为当前绑定发起新请求。
      if (_refreshingRevision == _bindingRevision) {
        return SilentRefresh.join(current);
      }
      return current.then(
        (_) =>
            _refresh(knownBinding: knownBinding, userInitiated: userInitiated),
      );
    }
    final revision = _bindingRevision;
    late final Future<void> future;
    future = SilentRefresh.track(
      () =>
          _refreshCurrent(
            revision,
            knownBinding: knownBinding,
            userInitiated: userInitiated,
          ).whenComplete(() {
            if (identical(_refreshing, future)) {
              _refreshing = null;
              _refreshingRevision = null;
            }
          }),
    );
    _refreshing = future;
    _refreshingRevision = revision;
    return SilentRefresh.join(future);
  }

  Future<void> _refreshCurrent(
    int revision, {
    bool? knownBinding,
    bool userInitiated = false,
  }) async {
    if (revision != _bindingRevision) {
      SilentRefresh.skipCurrent(reason: 'binding_changed');
      return;
    }
    final bound = knownBinding ?? await _bindingCheck();
    if (revision != _bindingRevision) {
      SilentRefresh.skipCurrent(reason: 'binding_changed');
      return;
    }
    _portalBound = bound;
    if (!bound) {
      SilentRefresh.skipCurrent(reason: 'not_bound');
      notifyListeners();
      return;
    }
    _loading = true;
    _manualRefreshing = userInitiated;
    _error = null;
    notifyListeners();
    try {
      final succeeded = await SilentRefresh.run(
        'campus_card.controller',
        action: () async {
          final cards = await _fetchCards();
          if (revision != _bindingRevision) {
            SilentRefresh.skipCurrent(reason: 'binding_changed');
            return;
          }
          if (cards.isEmpty) {
            _cards = const [];
            _selectedAccount = null;
            _detail = null;
            _records = const [];
            _currentPage = 0;
            _totalPages = 0;
            _total = 0;
            _loaded = true;
            _fetchedAt = _now();
            return;
          }
          final previous = _selectedAccount;
          final selected = cards.any((card) => card.account == previous)
              ? previous!
              : cards.first.account;
          final card = cards.firstWhere(
            (item) => item.account == selected,
            orElse: () => cards.first,
          );
          final detail = await _fetchDetail(card);
          if (revision != _bindingRevision) {
            SilentRefresh.skipCurrent(reason: 'binding_changed');
            return;
          }
          final page = await _fetchTurnover(selected, 1, pageSize);
          if (revision != _bindingRevision) {
            SilentRefresh.skipCurrent(reason: 'binding_changed');
            return;
          }
          _cards = cards;
          _selectedAccount = selected;
          _detail = detail;
          _fetchedAt = _now();
          _records = _dedupe(page.records);
          _currentPage = page.current;
          _totalPages = page.pages;
          _total = page.total;
          _loaded = true;
        },
        userInitiated: userInitiated,
        fields: {'has_data': _detail != null, 'record_count': _records.length},
      );
      if (!succeeded && userInitiated && revision == _bindingRevision) {
        _error = '刷新失败，请稍后再试';
      }
    } on PortalCredentialError catch (e) {
      SilentRefresh.failCurrent();
      if (revision == _bindingRevision) _error = e.message;
    } catch (_) {
      SilentRefresh.failCurrent();
    } finally {
      if (revision == _bindingRevision) {
        _loading = false;
        _manualRefreshing = false;
        notifyListeners();
      }
    }
  }

  /// 切换要查看的校园卡；切卡会重新查询余额与第一页流水。
  Future<void> selectCard(String account) async {
    final trimmed = account.trim();
    if (trimmed.isEmpty) return;
    CampusCard? card;
    for (final item in _cards) {
      if (item.account == trimmed) {
        card = item;
        break;
      }
    }
    if (card == null) return;
    final target = card;
    final previous = _selectedAccount;
    if (previous == trimmed && _detail != null) return;
    final revision = ++_bindingRevision;
    _selectedAccount = trimmed;
    _detail = null;
    _records = const [];
    _currentPage = 0;
    _totalPages = 0;
    _total = 0;
    _error = null;
    _loading = true;
    _loadingMore = false;
    _loadingMoreFuture = null;
    _loadingMoreAccount = null;
    _loadingMoreRevision = null;
    notifyListeners();
    // 旧卡的刷新/加载更多可能仍在返回，等它结束后再为当前卡发请求。
    if (_refreshing case final refreshing?) await refreshing;
    if (revision != _bindingRevision) return;
    try {
      final succeeded = await SilentRefresh.run(
        'campus_card.controller',
        action: () async {
          final detail = await _fetchDetail(target);
          if (revision != _bindingRevision) {
            SilentRefresh.skipCurrent(reason: 'selection_changed');
            return;
          }
          final page = await _fetchTurnover(trimmed, 1, pageSize);
          if (revision != _bindingRevision) {
            SilentRefresh.skipCurrent(reason: 'selection_changed');
            return;
          }
          _detail = detail;
          _fetchedAt = _now();
          _records = _dedupe(page.records);
          _currentPage = page.current;
          _totalPages = page.pages;
          _total = page.total;
        },
        userInitiated: true,
        trigger: 'card_changed',
      );
      if (!succeeded && revision == _bindingRevision) {
        _error = '刷新失败，请稍后再试';
      }
    } on PortalCredentialError catch (e) {
      SilentRefresh.failCurrent();
      if (revision == _bindingRevision) _error = e.message;
    } catch (_) {
      SilentRefresh.failCurrent();
    } finally {
      if (revision == _bindingRevision) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  /// 加载下一页流水；并发调用共用同一次请求。
  Future<void> loadMore() {
    final account = _selectedAccount;
    if (account == null || !hasMore || _loading || _loadingMore) {
      return SilentRefresh.join(_loadingMoreFuture ?? Future.value());
    }
    if (_loadingMoreFuture case final current?
        when _loadingMoreAccount == account &&
            _loadingMoreRevision == _bindingRevision) {
      return SilentRefresh.join(current);
    }
    final revision = _bindingRevision;
    final nextPage = _currentPage + 1;
    late final Future<void> future;
    future = SilentRefresh.track(
      () => _loadMoreCurrent(account, nextPage, revision).whenComplete(() {
        if (identical(_loadingMoreFuture, future)) {
          _loadingMoreFuture = null;
          _loadingMoreAccount = null;
          _loadingMoreRevision = null;
        }
      }),
    );
    _loadingMoreFuture = future;
    _loadingMoreAccount = account;
    _loadingMoreRevision = revision;
    return SilentRefresh.join(future);
  }

  Future<void> _loadMoreCurrent(
    String account,
    int nextPage,
    int revision,
  ) async {
    _loadingMore = true;
    notifyListeners();
    try {
      final succeeded = await SilentRefresh.run(
        'campus_card.controller',
        action: () async {
          final page = await _fetchTurnover(account, nextPage, pageSize);
          if (revision != _bindingRevision || _selectedAccount != account) {
            SilentRefresh.skipCurrent(reason: 'selection_changed');
            return;
          }
          _records = _dedupe([..._records, ...page.records]);
          _currentPage = page.current > nextPage ? page.current : nextPage;
          _totalPages = page.pages;
          _total = page.total;
        },
        userInitiated: true,
        trigger: 'load_more',
        fields: {'page': nextPage},
      );
      if (!succeeded && revision == _bindingRevision) {
        _error = '加载更多失败，请稍后再试';
      }
    } on PortalCredentialError catch (e) {
      SilentRefresh.failCurrent();
      if (revision == _bindingRevision) _error = e.message;
    } catch (_) {
      SilentRefresh.failCurrent();
    } finally {
      if (revision == _bindingRevision) {
        _loadingMore = false;
        notifyListeners();
      }
    }
  }

  List<CampusTurnoverRecord> _dedupe(Iterable<CampusTurnoverRecord> records) {
    final seen = <String>{};
    return List.unmodifiable([
      for (final record in records)
        if (seen.add(record.dedupeKey)) record,
    ]);
  }
}
