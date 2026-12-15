import 'package:flutter/foundation.dart';

import '../../core/auth/portal_credential_store.dart';
import '../../core/auth/portal_exceptions.dart';
import '../../core/refresh/silent_refresh.dart';
import '../../core/time_format.dart';
import 'academic_plan_api.dart';
import 'academic_plan_models.dart';
import 'academic_plan_store.dart';

/// 培养计划的全局状态：先读缓存，缓存不是今天拉的再自动刷新。
class AcademicPlanController extends ChangeNotifier {
  AcademicPlanController._()
    : _readCache = AcademicPlanStore.read,
      _saveCache = AcademicPlanStore.save,
      _fetch = AcademicPlanApi.fetch,
      _bindingCheck = _hasPortalBinding;

  /// 测试使用独立实例，避免请求学校接口或修改真实缓存。
  @visibleForTesting
  AcademicPlanController.forTesting({
    required this._readCache,
    required this._saveCache,
    required this._fetch,
    required this._bindingCheck,
  });

  static Future<bool> _hasPortalBinding() async =>
      await PortalCredentialStore.read() != null;

  final Future<AcademicPlan?> Function() _readCache;
  final Future<void> Function(AcademicPlan) _saveCache;
  final Future<AcademicPlan> Function() _fetch;
  final Future<bool> Function() _bindingCheck;

  static final AcademicPlanController instance = AcademicPlanController._();

  AcademicPlan? _plan;
  bool _loading = false;
  bool _manualRefreshing = false;
  String? _error;
  bool _portalBound = true;
  bool _cacheLoaded = false;
  Future<void>? _loadingCache;
  bool _started = false;
  Future<void>? _starting;
  Future<void>? _refreshing;
  int _bindingGeneration = 0;

  AcademicPlan? get plan => _plan;
  bool get loading => _loading;
  bool get manualRefreshing => _manualRefreshing;
  String? get error => _error;
  bool get portalBound => _portalBound;

  /// 仅读取本地缓存并检查门户绑定状态，不发起远端网络请求。
  Future<void> ensureCacheLoaded() {
    if (_cacheLoaded) return _loadingCache ?? Future.value();
    _cacheLoaded = true;
    return _loadingCache = _loadCacheAndBinding();
  }

  /// 读本地缓存，缓存过了自然天才自动刷新一次。
  Future<void> ensureStarted() {
    if (_started) return _starting ?? Future.value();
    _started = true;
    return _starting = _start();
  }

  /// 测试用：重置控制器状态并使在途异步操作失效。
  @visibleForTesting
  void debugReset() {
    _bindingGeneration++;
    _plan = null;
    _loading = false;
    _manualRefreshing = false;
    _error = null;
    _portalBound = true;
    _cacheLoaded = false;
    _loadingCache = null;
    _started = false;
    _starting = null;
    _refreshing = null;
  }

  Future<void> _readInitialCache(int generation) async {
    final cached = await _readCache();
    if (generation != _bindingGeneration) return;
    _plan = cached;
    notifyListeners();
  }

  Future<void> _loadCacheAndBinding() async {
    final generation = _bindingGeneration;
    await _readInitialCache(generation);
    if (generation != _bindingGeneration) return;
    final bound = await _bindingCheck();
    if (generation != _bindingGeneration) return;
    _portalBound = bound;
    notifyListeners();
  }

  Future<void> _start() async {
    final generation = _bindingGeneration;
    await ensureCacheLoaded();
    if (generation != _bindingGeneration) return;
    final cached = _plan;
    if (_portalBound && (cached == null || !isFetchedToday(cached.fetchedAt))) {
      await _runRefresh();
    }
  }

  /// 绑定或更换凭据后强制刷新；解绑仅更新状态，已有缓存保留。
  Future<void> onPortalBindingChanged(bool bound) async {
    final generation = ++_bindingGeneration;
    _portalBound = bound;
    _error = null;
    _loading = bound;
    if (!_cacheLoaded) {
      _cacheLoaded = true;
      _loadingCache = _readInitialCache(generation);
    }
    if (!_started) {
      _started = true;
      _starting = _loadingCache;
    }
    notifyListeners();
    if (!bound) return;
    await _loadingCache;
    if (generation != _bindingGeneration) return;
    await _starting;
    if (generation != _bindingGeneration) return;
    await _refreshing;
    if (generation != _bindingGeneration) return;
    await _runRefresh(checkBinding: false);
  }

  /// 手动刷新合并在途请求。
  Future<void> refresh() => _runRefresh(userInitiated: true);

  Future<void> _runRefresh({
    bool checkBinding = true,
    bool userInitiated = false,
  }) {
    if (_refreshing case final current?) return SilentRefresh.join(current);
    final generation = _bindingGeneration;
    late final Future<void> task;
    task = SilentRefresh.track(
      () =>
          _refresh(
            generation,
            checkBinding: checkBinding,
            userInitiated: userInitiated,
          ).whenComplete(() {
            if (identical(_refreshing, task)) _refreshing = null;
          }),
    );
    _refreshing = task;
    return SilentRefresh.join(task);
  }

  Future<void> _refresh(
    int generation, {
    required bool checkBinding,
    bool userInitiated = false,
  }) async {
    _loading = true;
    _manualRefreshing = userInitiated;
    _error = null;
    notifyListeners();
    try {
      if (checkBinding) {
        final bound = await _bindingCheck();
        if (generation != _bindingGeneration) {
          SilentRefresh.skipCurrent();
          return;
        }
        _portalBound = bound;
      }
      if (!_portalBound) {
        SilentRefresh.skipCurrent(reason: 'not_bound');
        return;
      }
      final succeeded = await SilentRefresh.run(
        'academic_plan.controller',
        action: () async {
          final plan = await _fetch();
          if (generation != _bindingGeneration) {
            SilentRefresh.skipCurrent();
            return;
          }
          await _saveCache(plan);
          if (generation != _bindingGeneration) {
            SilentRefresh.skipCurrent();
            return;
          }
          _plan = plan;
        },
        userInitiated: userInitiated,
        fields: {'has_cache': _plan != null},
      );
      if (!succeeded && userInitiated && generation == _bindingGeneration) {
        _error = '刷新失败，请稍后再试';
      }
    } on PortalCredentialError catch (e) {
      SilentRefresh.failCurrent();
      if (generation == _bindingGeneration) _error = e.message;
    } catch (_) {
      SilentRefresh.failCurrent();
    } finally {
      if (generation == _bindingGeneration) {
        _loading = false;
        _manualRefreshing = false;
        notifyListeners();
      }
    }
  }
}
