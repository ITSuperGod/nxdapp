import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/auth/portal_exceptions.dart';
import '../../core/colors.dart';
import '../../core/logging/app_log.dart';
import '../../core/navigation/app_page.dart';
import '../../core/network/campus_web_vpn.dart';
import '../../core/network/web_diagnostics.dart';
import 'chaoxing_work_detail_page.dart';
import 'chaoxing_work_models.dart';
import 'chaoxing_work_parser.dart';

enum _ChaoxingStage { preparing, login, ready, loadingList, list, error }

enum _ErrorRetry { bootstrap, fetch, openWeb }

class _FetchedPage {
  const _FetchedPage(this.url, this.html);

  final String url;
  final String html;
}

class _PendingLoad {
  _PendingLoad(this.completer);

  final Completer<_FetchedPage> completer;
}

class _PageLoadException implements Exception {
  const _PageLoadException(this.message);

  final String message;
}

class _SessionExpiredDuringFetch implements Exception {
  const _SessionExpiredDuringFetch();
}

class _RiskControlDuringFetch implements Exception {
  const _RiskControlDuringFetch();
}

/// 学习通未完成作业原生页：登录与抓取都在同源 WebView 内完成，页面与日志不回传 Cookie。
class ChaoxingWorkPage extends StatefulWidget {
  const ChaoxingWorkPage({super.key});

  @override
  State<ChaoxingWorkPage> createState() => _ChaoxingWorkPageState();
}

class _ChaoxingWorkPageState extends State<ChaoxingWorkPage> {
  static final _log = AppLog.logger('mini_apps.chaoxing_work');

  static const _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';
  static const _readHtmlScript =
      'document.documentElement ? document.documentElement.outerHTML : ""';
  static const _probeScript = r'''(() => {
  const title = String(document.title || '').trim();
  const host = String(location.hostname || '').toLowerCase();
  const path = String(location.pathname || '');
  const html = document.documentElement ? document.documentElement.innerHTML : '';
  const login = ((host === 'passport2.chaoxing.com' && /\/login/i.test(path)) ||
      title === '用户登录' || !!document.getElementById('loginBtn'));
  const positive = !!document.getElementById('frame_content') ||
      !!document.getElementById('siteName') || /var\s+uid\s*=/.test(html);
  return JSON.stringify({host, path, login, positive});
})()''';

  late final WebViewController _web;
  late final WebDiagnostics _diagnostics;
  late final CampusWebVpnLease _vpn;

  bool _disposed = false;
  bool _loginChecking = false;
  bool _loginLoading = true;
  bool _fetchingList = false;
  bool _errorCanOpenWeb = false;
  bool _resumeFetchAfterLogin = false;

  _ChaoxingStage _stage = _ChaoxingStage.preparing;
  _ErrorRetry _errorRetry = _ErrorRetry.bootstrap;
  String? _errorMessage;
  String? _loginNotice;
  String? _listNotice;
  DateTime? _lastFetchedAt;

  final List<ChaoxingWorkItem> _items = <ChaoxingWorkItem>[];
  final Map<String, ChaoxingWorkItem> _itemsById = <String, ChaoxingWorkItem>{};
  final Set<String> _openingIds = <String>{};
  final Set<String> _pendingDetailIds = <String>{};
  final List<String> _priorityDetailIds = <String>[];
  final Map<String, List<Completer<ChaoxingWorkItem?>>> _detailWaiters =
      <String, List<Completer<ChaoxingWorkItem?>>>{};

  int _generation = 0;
  String? _inFlightDetailId;
  _PendingLoad? _pendingLoad;
  Future<void>? _workerFuture;

  @override
  void initState() {
    super.initState();
    _vpn = CampusWebVpn.instance.register(
      useCampusVpn: false,
      onLost: (error) {
        if (!mounted || _disposed) return;
        _setError(error.message, retry: _ErrorRetry.bootstrap);
      },
    );
    _web = WebViewController();
    _diagnostics = WebDiagnostics(_web, scope: 'mini_apps.chaoxing_work');
    _web
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (url) {
            _diagnostics.pageStarted(url);
            if (_disposed || !mounted) return;
            if (_stage == _ChaoxingStage.login && !_loginLoading) {
              setState(() => _loginLoading = true);
            }
          },
          onPageFinished: (url) async {
            await _diagnostics.pageFinished(url);
            if (_disposed || !mounted) return;
            await _handlePageFinished(url);
          },
          onWebResourceError: (error) {
            _diagnostics.resourceError(error);
            _handleResourceError(error);
          },
          onHttpError: _diagnostics.httpError,
          onNavigationRequest: _onNavigationRequest,
        ),
      )
      ..setOnJavaScriptAlertDialog((request) async {
        if (!mounted || _disposed) return;
        final message = request.message.trim();
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('学习通提示'),
            content: Text(message.isEmpty ? '页面已返回提示。' : message),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('知道了'),
              ),
            ],
          ),
        );
      })
      ..setOnJavaScriptConfirmDialog((request) async {
        if (!mounted || _disposed) return false;
        final message = request.message.trim();
        final result = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('学习通提示'),
            content: Text(message.isEmpty ? '是否继续当前操作？' : message),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('确定'),
              ),
            ],
          ),
        );
        return result ?? false;
      });
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _completeWaiters(null);
    _diagnostics.dispose();
    unawaited(_vpn.release());
    super.dispose();
  }

  NavigationDecision _onNavigationRequest(NavigationRequest request) {
    if (!request.isMainFrame) return NavigationDecision.navigate;
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    if (_stage == _ChaoxingStage.preparing || _stage == _ChaoxingStage.login) {
      // 登录阶段允许学校 SSO/IdP 等外部页面，避免打断统一身份认证。
      if (uri.scheme == 'http' ||
          uri.scheme == 'https' ||
          uri.scheme == 'about') {
        return NavigationDecision.navigate;
      }
      return NavigationDecision.prevent;
    }
    if (isAllowedChaoxingUrl(uri) || request.url == 'about:blank') {
      return NavigationDecision.navigate;
    }
    return NavigationDecision.prevent;
  }

  Future<void> _bootstrap() async {
    if (_disposed) return;
    try {
      await _diagnostics.attach();
    } catch (error, stackTrace) {
      _log.warning(
        'capture.attach_failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
    if (_disposed || !mounted) return;
    setState(() {
      _stage = _ChaoxingStage.preparing;
      _loginLoading = true;
      _loginNotice = null;
      _errorMessage = null;
      _fetchingList = false;
      _resumeFetchAfterLogin = false;
      _items.clear();
      _itemsById.clear();
      _openingIds.clear();
      _pendingDetailIds.clear();
      _priorityDetailIds.clear();
      _completeWaiters(null);
    });
    try {
      await _vpn.prepare();
      if (_disposed) return;
      await _web.setUserAgent(_desktopUserAgent);
      if (_disposed) return;
      await _web.loadRequest(chaoxingHomeUri);
    } on PortalException catch (error) {
      if (_disposed || !mounted) return;
      _setError(error.message, retry: _ErrorRetry.bootstrap);
    } catch (error, stackTrace) {
      _log.warning(
        'page.load_failed',
        error: error,
        stackTrace: stackTrace,
        fields: {'stage': 'bootstrap'},
      );
      if (_disposed || !mounted) return;
      _setError('无法打开学习通，请检查网络后重试。', retry: _ErrorRetry.bootstrap);
    }
  }

  Future<void> _handlePageFinished(String url) async {
    if (_disposed || !mounted) return;
    final pending = _pendingLoad;
    if (pending != null) {
      await _completePending(pending, url);
      return;
    }
    if (_stage == _ChaoxingStage.preparing || _stage == _ChaoxingStage.login) {
      await _probeLoginState();
    }
  }

  Future<void> _completePending(_PendingLoad pending, String url) async {
    if (!identical(_pendingLoad, pending)) return;
    _pendingLoad = null;
    if (pending.completer.isCompleted) return;
    try {
      final html = await _readDocumentHtml();
      var finalUrl = url;
      try {
        final current = await _web.currentUrl();
        if (current != null && current.isNotEmpty) finalUrl = current;
      } catch (_) {
        // 取不到最终地址时使用回调里的 URL。
      }
      if (!pending.completer.isCompleted) {
        pending.completer.complete(_FetchedPage(finalUrl, html));
      }
    } catch (_) {
      if (!pending.completer.isCompleted) {
        pending.completer.completeError(const _PageLoadException('无法读取页面内容'));
      }
    }
  }

  Future<String> _readDocumentHtml() async {
    final raw = await _web
        .runJavaScriptReturningResult(_readHtmlScript)
        .timeout(const Duration(seconds: 12));
    return _decodeJsString(raw);
  }

  Future<_FetchedPage> _loadPage(
    Uri uri, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (_pendingLoad != null) {
      throw const _PageLoadException('上一次页面加载尚未结束');
    }
    final pending = _PendingLoad(Completer<_FetchedPage>());
    _pendingLoad = pending;
    try {
      await _web.loadRequest(uri);
    } catch (error) {
      if (identical(_pendingLoad, pending)) _pendingLoad = null;
      if (!pending.completer.isCompleted) {
        pending.completer.completeError(error);
      }
      rethrow;
    }
    try {
      return await pending.completer.future.timeout(timeout);
    } on TimeoutException {
      if (identical(_pendingLoad, pending)) _pendingLoad = null;
      rethrow;
    }
  }

  void _handleResourceError(WebResourceError error) {
    if (error.isForMainFrame != true) return;
    final pending = _pendingLoad;
    if (pending != null) {
      _pendingLoad = null;
      if (!pending.completer.isCompleted) {
        pending.completer.completeError(const _PageLoadException('网络连接失败'));
      }
      return;
    }
    if (_disposed || !mounted) return;
    if (_stage == _ChaoxingStage.preparing) {
      _setError('无法打开学习通，请检查网络后重试。', retry: _ErrorRetry.bootstrap);
    } else if (_stage == _ChaoxingStage.login) {
      setState(() => _loginLoading = false);
      _showSnack('网页加载失败，请检查网络后重试');
    }
  }

  Future<void> _probeLoginState() async {
    if (_disposed || !mounted || _loginChecking) return;
    _loginChecking = true;
    try {
      final raw = await _web
          .runJavaScriptReturningResult(_probeScript)
          .timeout(const Duration(seconds: 8));
      if (_disposed || !mounted) return;
      final map = _decodeJsMap(raw);
      if (map == null) {
        if (_stage == _ChaoxingStage.preparing) {
          _setLoginStage(notice: null);
        }
        return;
      }
      final login = map['login'] == true;
      final host = (map['host'] ?? '').toString().toLowerCase();
      final path = (map['path'] ?? '').toString();
      final positive = map['positive'] == true;
      if (login) {
        _setLoginStage(
          notice: _stage == _ChaoxingStage.login ? _loginNotice : null,
        );
        return;
      }
      if (isChaoxingHost(host) &&
          (positive ||
              (host == 'i.chaoxing.com' && path.startsWith('/base')))) {
        _onLoggedIn();
        return;
      }
      if (_stage == _ChaoxingStage.preparing) {
        _setLoginStage(notice: null);
      } else if (_stage == _ChaoxingStage.login && mounted) {
        setState(() => _loginLoading = false);
      }
    } catch (error, stackTrace) {
      _log.warning(
        'login.probe_failed',
        error: error,
        stackTrace: stackTrace,
        fields: {'stage': _stage.name},
      );
      if (_disposed || !mounted) return;
      if (_stage == _ChaoxingStage.preparing) {
        _setLoginStage(notice: null);
      } else if (_stage == _ChaoxingStage.login) {
        setState(() => _loginLoading = false);
      }
    } finally {
      _loginChecking = false;
    }
  }

  void _setLoginStage({String? notice}) {
    if (_disposed || !mounted) return;
    if (_stage == _ChaoxingStage.login &&
        !_loginLoading &&
        notice == _loginNotice) {
      return;
    }
    setState(() {
      _stage = _ChaoxingStage.login;
      _loginLoading = false;
      _loginNotice = notice;
      _errorMessage = null;
    });
  }

  void _onLoggedIn() {
    if (_disposed || !mounted) return;
    final resume = _resumeFetchAfterLogin;
    _resumeFetchAfterLogin = false;
    _log.info('login.detected');
    setState(() {
      _stage = _ChaoxingStage.ready;
      _loginLoading = false;
      _loginNotice = null;
      _errorMessage = null;
    });
    if (resume) unawaited(_fetchWorks());
  }

  Future<void> _confirmLogin() async {
    if (_loginLoading || _disposed || !mounted) return;
    setState(() {
      _loginLoading = true;
      _loginNotice = null;
    });
    try {
      await _web.loadRequest(chaoxingHomeUri);
    } catch (error, stackTrace) {
      _log.warning(
        'login.recheck_failed',
        error: error,
        stackTrace: stackTrace,
      );
      if (_disposed || !mounted) return;
      setState(() => _loginLoading = false);
      _showSnack('无法打开学习通，请检查网络后重试');
    }
  }

  void _showWebForUser() {
    if (_disposed || !mounted) return;
    _resumeFetchAfterLogin = true;
    setState(() {
      _stage = _ChaoxingStage.login;
      _loginLoading = false;
      _loginNotice = '请在页面中完成安全验证或重新登录，完成后点击下方「我已登录，继续」。';
      _errorMessage = null;
    });
  }

  void _handleSessionExpired() {
    if (_disposed || !mounted) return;
    _log.info('session.expired');
    _generation++;
    _fetchingList = false;
    _pendingDetailIds.clear();
    _priorityDetailIds.clear();
    _completeWaiters(null);
    _resumeFetchAfterLogin = true;
    setState(() {
      _stage = _ChaoxingStage.login;
      _loginLoading = false;
      _loginNotice = '登录状态已失效，请重新登录学习通。';
      _errorMessage = null;
      _openingIds.clear();
    });
  }

  void _handleRiskControlDuringEnrichment() {
    if (_disposed || !mounted) return;
    _log.warning('detail.risk_control');
    _generation++;
    _pendingDetailIds.clear();
    _priorityDetailIds.clear();
    _completeWaiters(null);
    setState(() {
      _listNotice = '触发学习通安全验证，部分作业详情暂未加载。可下拉刷新重试。';
    });
  }

  Future<void> _fetchWorks() async {
    if (_disposed || !mounted || _fetchingList) return;
    _fetchingList = true;
    final generation = ++_generation;
    _pendingDetailIds.clear();
    _priorityDetailIds.clear();
    _completeWaiters(null);
    setState(() {
      _stage = _ChaoxingStage.loadingList;
      _errorMessage = null;
      _listNotice = null;
      _loginLoading = false;
      _openingIds.clear();
    });
    try {
      final worker = _workerFuture;
      if (worker != null) {
        try {
          await worker;
        } catch (_) {
          // 旧的后台详情任务退出失败不影响重新获取。
        }
      }
      if (_disposed || !mounted || generation != _generation) return;
      _log.info('list.fetch_start');
      _FetchedPage page;
      try {
        page = await _loadPage(
          chaoxingWorkListUri,
          timeout: const Duration(seconds: 20),
        );
      } on TimeoutException {
        if (_disposed || !mounted || generation != _generation) return;
        _log.warning('list.timeout');
        _setError('获取学习通作业超时，请检查网络后重试。', retry: _ErrorRetry.fetch);
        return;
      } on _PageLoadException catch (error) {
        if (_disposed || !mounted || generation != _generation) return;
        _log.warning('list.load_failed', fields: {'reason': error.message});
        _setError('获取学习通作业失败，请检查网络后重试。', retry: _ErrorRetry.fetch);
        return;
      } catch (error, stackTrace) {
        if (_disposed || !mounted || generation != _generation) return;
        _log.warning('list.load_failed', error: error, stackTrace: stackTrace);
        _setError('获取学习通作业失败，请检查网络后重试。', retry: _ErrorRetry.fetch);
        return;
      }
      if (_disposed || !mounted || generation != _generation) return;
      final kind = classifyChaoxingPage(page.html, page.url);
      if (kind == ChaoxingPageKind.login) {
        _fetchingList = false;
        _handleSessionExpired();
        return;
      }
      if (kind == ChaoxingPageKind.riskControl) {
        _log.warning('list.risk_control');
        _setError(
          '触发了学习通安全验证，请稍后重试或打开学习通网页处理。',
          retry: _ErrorRetry.openWeb,
          canOpenWeb: true,
        );
        return;
      }
      if (kind == ChaoxingPageKind.blocked) {
        _log.warning('list.blocked');
        _setError(
          '学习通返回访问受限，请稍后重试。',
          retry: _ErrorRetry.openWeb,
          canOpenWeb: true,
        );
        return;
      }
      final now = DateTime.now().toUtc();
      final parsed = parseChaoxingWorkList(
        page.html,
        pageUrl: Uri.tryParse(page.url) ?? chaoxingWorkListUri,
        nowUtc: now,
      );
      if (!parsed.recognized) {
        _log.warning('list.schema_changed');
        _setError('学习通页面结构可能已更新，暂时无法解析未完成作业。', retry: _ErrorRetry.fetch);
        return;
      }
      final unfinished = parsed.items
          .where((item) => !item.isCompleted)
          .toList(growable: false);
      final sorted = sortChaoxingWorks(unfinished, nowUtc: now);
      if (_disposed || !mounted || generation != _generation) return;
      setState(() {
        _items
          ..clear()
          ..addAll(sorted);
        _itemsById
          ..clear()
          ..addEntries(sorted.map((item) => MapEntry(item.id, item)));
        _lastFetchedAt = now;
        _stage = _ChaoxingStage.list;
        _errorMessage = null;
        _listNotice = null;
      });
      _log.info(
        'list.fetched',
        fields: {
          'count': sorted.length,
          'closed': sorted.where((item) => item.closed).length,
          'detail_missing': sorted
              .where((item) => item.detailUrl == null)
              .length,
        },
      );
      _startEnrichment(generation);
    } finally {
      _fetchingList = false;
    }
  }

  void _startEnrichment(int generation) {
    if (_disposed || !mounted) return;
    final queue = <String>[];
    for (final item in _items) {
      if (item.closed || item.detailUrl == null) continue;
      queue.add(item.id);
    }
    if (queue.isEmpty) return;
    const maxDetails = 30;
    if (queue.length > maxDetails) {
      _pendingDetailIds.addAll(queue.take(maxDetails));
      if (_listNotice == null) {
        setState(() {
          _listNotice = '未完成作业较多，仅自动读取前 $maxDetails 项详情，其余可点击查看。';
        });
      }
    } else {
      _pendingDetailIds.addAll(queue);
    }
    unawaited(_ensureWorker(generation));
  }

  Future<void> _ensureWorker(int generation) {
    final existing = _workerFuture;
    if (existing != null) return existing;
    final future = _runEnrichment(generation);
    _workerFuture = future;
    unawaited(
      future.whenComplete(() {
        if (!identical(_workerFuture, future)) return;
        _workerFuture = null;
        if (!_disposed &&
            mounted &&
            generation == _generation &&
            _stage == _ChaoxingStage.list &&
            (_priorityDetailIds.isNotEmpty || _pendingDetailIds.isNotEmpty)) {
          unawaited(_ensureWorker(generation));
        }
      }),
    );
    return future;
  }

  Future<void> _runEnrichment(int generation) async {
    final started = DateTime.now();
    var backgroundLoaded = 0;
    while (!_disposed && mounted && generation == _generation) {
      String? id;
      if (_priorityDetailIds.isNotEmpty) {
        id = _priorityDetailIds.removeAt(0);
      } else if (_pendingDetailIds.isNotEmpty) {
        final overBudget =
            backgroundLoaded >= 30 ||
            DateTime.now().difference(started) > const Duration(seconds: 45);
        if (overBudget) {
          final stale = _pendingDetailIds.toList(growable: false);
          _pendingDetailIds.clear();
          if (mounted && !_disposed) {
            setState(() {
              for (final itemId in stale) {
                final item = _itemsById[itemId];
                if (item == null || item.detail != null) continue;
                final updated = item.withDetailError('详情未在本次获取中加载，可点击重试');
                _itemsById[itemId] = updated;
                final index = _items.indexWhere((entry) => entry.id == itemId);
                if (index >= 0) _items[index] = updated;
              }
              _listNotice = '部分作业详情未在本次获取中加载，可点击作业重试。';
            });
          }
          break;
        }
        id = _pendingDetailIds.first;
        _pendingDetailIds.remove(id);
        backgroundLoaded++;
      } else {
        break;
      }
      final item = _itemsById[id];
      if (item == null || item.detail != null || item.detailUrl == null) {
        _resolveWaiters(id, item?.detail != null ? item : null);
        continue;
      }
      _inFlightDetailId = id;
      ChaoxingWorkItem? result;
      try {
        result = await _fetchOneDetail(item, generation);
      } on _SessionExpiredDuringFetch {
        _inFlightDetailId = null;
        _handleSessionExpired();
        break;
      } on _RiskControlDuringFetch {
        _inFlightDetailId = null;
        _handleRiskControlDuringEnrichment();
        break;
      } catch (error, stackTrace) {
        _log.warning(
          'detail.unexpected_error',
          error: error,
          stackTrace: stackTrace,
        );
        result = item.withDetailError('详情读取失败，请点击重试');
      } finally {
        _inFlightDetailId = null;
      }
      if (_disposed || !mounted || generation != _generation) {
        _resolveWaiters(id, null);
        break;
      }
      if (result != null) {
        _applyDetail(result);
        if (result.isCompleted) {
          _resolveWaiters(id, null);
        } else {
          _resolveWaiters(id, _itemsById[id] ?? result);
        }
      } else {
        _resolveWaiters(id, _itemsById[id]);
      }
      if (_disposed || generation != _generation) break;
      if (_priorityDetailIds.isNotEmpty || _pendingDetailIds.isNotEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
    _inFlightDetailId = null;
  }

  Future<ChaoxingWorkItem?> _fetchOneDetail(
    ChaoxingWorkItem item,
    int generation,
  ) async {
    final url = item.detailUrl;
    if (url == null) return item.withDetailError('未提供详情链接');
    _FetchedPage page;
    try {
      page = await _loadPage(url, timeout: const Duration(seconds: 12));
    } on TimeoutException {
      return item.withDetailError('详情读取超时，请点击重试');
    } on _PageLoadException catch (error) {
      return item.withDetailError('详情读取失败：${error.message}');
    } catch (error, stackTrace) {
      _log.warning('detail.load_failed', error: error, stackTrace: stackTrace);
      return item.withDetailError('详情读取失败，请点击重试');
    }
    if (_disposed || !mounted || generation != _generation) return null;
    final kind = classifyChaoxingPage(page.html, page.url);
    if (kind == ChaoxingPageKind.login) {
      throw const _SessionExpiredDuringFetch();
    }
    if (kind == ChaoxingPageKind.riskControl) {
      throw const _RiskControlDuringFetch();
    }
    if (kind == ChaoxingPageKind.blocked) {
      return item.withDetailError('详情链接无效或已失效');
    }
    final now = DateTime.now().toUtc();
    try {
      final parsed = parseChaoxingWorkDetail(
        page.html,
        pageUrl: Uri.tryParse(page.url) ?? url,
        nowUtc: now,
        fallbackTitle: item.title,
        fallbackCourse: item.course,
      );
      final adjusted = adjustChaoxingDetailYear(
        parsed,
        nowUtc: now,
        listEstimatedDueAt: item.estimatedDueAt,
      );
      _log.info(
        'detail.fetched',
        fields: {
          'has_due': adjusted.dueAt != null,
          'year_inferred': adjusted.yearInferred,
          'has_status': adjusted.status.isNotEmpty,
        },
      );
      return item.withDetail(adjusted);
    } catch (error, stackTrace) {
      _log.warning('detail.parse_failed', error: error, stackTrace: stackTrace);
      return item.withDetailError('详情解析失败，请点击重试');
    }
  }

  void _applyDetail(ChaoxingWorkItem updated) {
    if (_disposed || !mounted) return;
    setState(() {
      if (updated.isCompleted) {
        _items.removeWhere((item) => item.id == updated.id);
        _itemsById.remove(updated.id);
        _pendingDetailIds.remove(updated.id);
        _priorityDetailIds.remove(updated.id);
      } else {
        final index = _items.indexWhere((item) => item.id == updated.id);
        if (index >= 0) {
          _items[index] = updated;
          _itemsById[updated.id] = updated;
        }
      }
    });
  }

  void _completeWaiters(String? id, [ChaoxingWorkItem? item]) {
    if (id != null) {
      final waiters = _detailWaiters.remove(id);
      if (waiters == null) return;
      for (final waiter in waiters) {
        if (!waiter.isCompleted) waiter.complete(item);
      }
      return;
    }
    final all = _detailWaiters.values.toList(growable: false);
    _detailWaiters.clear();
    for (final waiters in all) {
      for (final waiter in waiters) {
        if (!waiter.isCompleted) waiter.complete(null);
      }
    }
  }

  void _resolveWaiters(String id, ChaoxingWorkItem? item) {
    _completeWaiters(id, item);
  }

  Future<ChaoxingWorkItem?> _requestDetail(ChaoxingWorkItem item) {
    final current = _itemsById[item.id] ?? item;
    if (current.detail != null) return Future.value(current);
    if (current.detailUrl == null) return Future.value(current);
    final generation = _generation;
    final completer = Completer<ChaoxingWorkItem?>();
    _detailWaiters.putIfAbsent(item.id, () => []).add(completer);
    if (_inFlightDetailId != item.id && !_priorityDetailIds.contains(item.id)) {
      _priorityDetailIds.add(item.id);
      _pendingDetailIds.remove(item.id);
    }
    unawaited(_ensureWorker(generation));
    return completer.future;
  }

  Future<void> _openWork(ChaoxingWorkItem item) async {
    if (_openingIds.contains(item.id)) return;
    final current = _itemsById[item.id] ?? item;
    if (current.detail != null || current.detailUrl == null) {
      _pushDetail(current);
      return;
    }
    setState(() => _openingIds.add(current.id));
    ChaoxingWorkItem? result;
    try {
      result = await _requestDetail(current);
    } catch (_) {
      result = null;
    }
    if (_disposed || !mounted) return;
    setState(() => _openingIds.remove(current.id));
    if (result == null) {
      if (_itemsById[current.id] == null) {
        _showSnack('该作业已完成，已从未完成列表移除');
      } else {
        _showSnack('作业详情获取失败，请稍后重试');
      }
      return;
    }
    if (result.isCompleted) {
      _showSnack('该作业已完成，已从未完成列表移除');
      return;
    }
    if (result.detail == null && result.detailUrl != null) {
      _showSnack(result.detailError ?? '作业详情获取失败，请稍后重试');
      return;
    }
    _pushDetail(result);
  }

  void _pushDetail(ChaoxingWorkItem item) {
    Navigator.of(context).push<void>(
      AppPageRoute<void>(builder: (_) => ChaoxingWorkDetailPage(item: item)),
    );
  }

  void _setError(
    String message, {
    required _ErrorRetry retry,
    bool canOpenWeb = false,
  }) {
    if (_disposed || !mounted) return;
    setState(() {
      _stage = _ChaoxingStage.error;
      _errorMessage = message;
      _errorRetry = retry;
      _errorCanOpenWeb = canOpenWeb;
      _loginLoading = false;
      _errorMessage = message;
    });
  }

  void _retryError() {
    switch (_errorRetry) {
      case _ErrorRetry.bootstrap:
        unawaited(_bootstrap());
      case _ErrorRetry.fetch:
        unawaited(_fetchWorks());
      case _ErrorRetry.openWeb:
        _showWebForUser();
    }
  }

  void _onRefreshPressed() {
    if (_loginLoading || _fetchingList) return;
    if (_stage == _ChaoxingStage.login) {
      unawaited(_confirmLogin());
      return;
    }
    if (_stage == _ChaoxingStage.list || _stage == _ChaoxingStage.loadingList) {
      unawaited(_fetchWorks());
      return;
    }
    if (_stage == _ChaoxingStage.error) {
      _retryError();
      return;
    }
    if (_stage == _ChaoxingStage.ready) {
      unawaited(_fetchWorks());
    }
  }

  void _showSnack(String message) {
    if (!mounted || _disposed) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
    );
  }

  bool _isAwaitingDetail(String id) {
    return _inFlightDetailId == id ||
        _openingIds.contains(id) ||
        _priorityDetailIds.contains(id) ||
        _pendingDetailIds.contains(id);
  }

  Map<String, dynamic>? _decodeJsMap(Object? value) {
    Object? decoded = value;
    try {
      if (decoded is String) {
        decoded = jsonDecode(decoded);
        if (decoded is String) decoded = jsonDecode(decoded);
      }
    } catch (_) {
      return null;
    }
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return null;
  }

  String _decodeJsString(Object? value) {
    if (value is! String) return value?.toString() ?? '';
    var text = value;
    for (var i = 0; i < 2; i++) {
      final trimmed = text.trimLeft();
      if (trimmed.isEmpty) return '';
      if (!(trimmed.startsWith('"') || trimmed.startsWith('{'))) break;
      try {
        final decoded = jsonDecode(text);
        if (decoded is String) {
          text = decoded;
          continue;
        }
        return decoded?.toString() ?? '';
      } catch (_) {
        break;
      }
    }
    return text;
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final showWeb = _stage == _ChaoxingStage.login;
    final busyForRefresh =
        _loginLoading ||
        _fetchingList ||
        _stage == _ChaoxingStage.preparing ||
        _stage == _ChaoxingStage.loadingList;
    final showRefresh =
        _stage == _ChaoxingStage.login ||
        _stage == _ChaoxingStage.list ||
        _stage == _ChaoxingStage.error ||
        _stage == _ChaoxingStage.ready;
    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(
        title: const Text('学习通作业'),
        actions: [
          if (showRefresh)
            IconButton(
              tooltip: '刷新',
              onPressed: busyForRefresh ? null : _onRefreshPressed,
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      bottomNavigationBar: showWeb ? _buildLoginBar(context) : null,
      body: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !showWeb,
              child: ExcludeSemantics(
                excluding: !showWeb,
                child: Opacity(
                  opacity: showWeb ? 1 : 0,
                  child: WebViewWidget(controller: _web),
                ),
              ),
            ),
          ),
          if (!showWeb)
            Positioned.fill(
              child: ColoredBox(
                color: palette.pageBg,
                child: _buildContent(context),
              ),
            ),
          if (showWeb && _loginLoading)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(
                minHeight: 2,
                color: palette.accent,
                backgroundColor: palette.divider,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLoginBar(BuildContext context) {
    final palette = AppPalette.of(context);
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          color: palette.surface,
          border: Border(top: BorderSide(color: palette.divider)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_loginNotice != null) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: palette.warning,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _loginNotice!,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: palette.titleText,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    '请登录学习通；支持学校统一身份认证，登录成功后自动继续。',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: palette.labelText,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: _loginLoading
                      ? null
                      : () => unawaited(_confirmLogin()),
                  child: Text(_loginLoading ? '检测中…' : '我已登录，继续'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    switch (_stage) {
      case _ChaoxingStage.preparing:
        return _LoadingView(title: '正在打开学习通…', message: '首次进入需要登录学习通账号。');
      case _ChaoxingStage.login:
        return const SizedBox.shrink();
      case _ChaoxingStage.ready:
        return _ReadyView(onFetch: () => unawaited(_fetchWorks()));
      case _ChaoxingStage.loadingList:
        return _LoadingView(title: '正在获取未完成作业…', message: '仅读取本人学习通作业列表，请稍候。');
      case _ChaoxingStage.list:
        return _buildList(context);
      case _ChaoxingStage.error:
        return _ErrorView(
          message: _errorMessage ?? '操作失败，请稍后重试。',
          onRetry: _retryError,
          onOpenWeb: _errorCanOpenWeb && _errorRetry != _ErrorRetry.openWeb
              ? _showWebForUser
              : null,
        );
    }
  }

  Widget _buildList(BuildContext context) {
    final palette = AppPalette.of(context);
    final now = DateTime.now().toUtc();
    if (_items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _fetchWorks,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(24, 72, 24, 28),
          children: [
            Icon(Icons.task_alt_rounded, size: 48, color: palette.success),
            const SizedBox(height: 12),
            Text(
              '暂无未完成作业',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: palette.titleText,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '学习通当前没有未完成的作业，或页面未返回待办。下拉可重新获取。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, height: 1.55, color: palette.hint),
            ),
            const SizedBox(height: 18),
            Center(
              child: OutlinedButton.icon(
                onPressed: _fetchingList
                    ? null
                    : () => unawaited(_fetchWorks()),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重新获取'),
              ),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _fetchWorks,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '未完成作业',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_items.length} 项 · 更新于 '
                      '${_lastFetchedAt == null ? '--' : formatChaoxingBeijingTime(_lastFetchedAt!)}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: palette.labelText,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: _fetchingList
                    ? null
                    : () => unawaited(_fetchWorks()),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(_fetchingList ? '获取中' : '刷新'),
              ),
            ],
          ),
          if (_listNotice != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: palette.warning.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: palette.warning,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _listNotice!,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.5,
                        color: palette.titleText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 4),
          for (final item in _items)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _WorkCard(
                item: item,
                now: now,
                awaitingDetail: _isAwaitingDetail(item.id),
                opening: _openingIds.contains(item.id),
                onTap: () => unawaited(_openWork(item)),
              ),
            ),
          const SizedBox(height: 14),
          Text(
            '点击作业可查看原生解析详情；截止时间来自学习通只读页面，仅供参考。',
            style: TextStyle(fontSize: 12, height: 1.5, color: palette.hint),
          ),
        ],
      ),
    );
  }
}

class _LoadingView extends StatelessWidget {
  const _LoadingView({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2.6,
                color: palette.accent,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: palette.titleText,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, height: 1.5, color: palette.hint),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadyView extends StatelessWidget {
  const _ReadyView({required this.onFetch});

  final VoidCallback onFetch;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: palette.accent.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.assignment_turned_in_outlined,
                size: 32,
                color: palette.accent,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              '已登录学习通',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: palette.titleText,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '点击下方按钮，一次获取本人未完成的作业与截止时间；点击作业可查看原生解析详情。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.55,
                color: palette.labelText,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onFetch,
              icon: const Icon(Icons.sync_rounded),
              label: const Text('一键获取未完成作业'),
            ),
            const SizedBox(height: 14),
            Text(
              '仅读取本人作业信息，不会提交或修改作业。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, height: 1.5, color: palette.hint),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.message,
    required this.onRetry,
    this.onOpenWeb,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback? onOpenWeb;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 44, color: palette.hint),
            const SizedBox(height: 12),
            Text(
              '学习通暂时不可用',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: palette.titleText,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, height: 1.55, color: palette.hint),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                if (onOpenWeb != null)
                  OutlinedButton(
                    onPressed: onOpenWeb,
                    child: const Text('打开学习通网页'),
                  ),
                FilledButton(onPressed: onRetry, child: const Text('重试')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkCard extends StatelessWidget {
  const _WorkCard({
    required this.item,
    required this.now,
    required this.awaitingDetail,
    required this.opening,
    required this.onTap,
  });

  final ChaoxingWorkItem item;
  final DateTime now;
  final bool awaitingDetail;
  final bool opening;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final due = item.displayDueAt;
    final overdue = item.closed || (due != null && !due.isAfter(now));
    final statusLabel = overdue ? '已截止' : item.displayStatus;
    final statusColor = overdue ? palette.danger : palette.accent;
    final detailError = item.detailError;

    String duePrimary;
    String? dueSecondary;
    if (due != null) {
      duePrimary =
          '${item.hasAbsoluteDeadline ? '截止' : '预计截止'} ${formatChaoxingBeijingTime(due)}';
      if (overdue) {
        dueSecondary = '已截止';
      } else {
        dueSecondary = chaoxingRelativeDeadlineLabel(due, now);
        if (!item.hasAbsoluteDeadline) {
          dueSecondary = '$dueSecondary · 根据列表剩余时间估算';
        }
      }
    } else if (item.closed) {
      duePrimary = '已截止';
    } else if (awaitingDetail) {
      duePrimary = '正在确认截止时间…';
    } else if (item.detailUrl != null && detailError == null) {
      duePrimary = '点击获取截止时间';
    } else {
      duePrimary = '截止时间未知';
    }
    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: opening ? null : onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.divider),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            statusLabel,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: statusColor,
                            ),
                          ),
                        ),
                        if (item.displayCourse.isNotEmpty)
                          Text(
                            item.displayCourse,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: palette.labelText,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      item.displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.45,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          overdue
                              ? Icons.event_busy_rounded
                              : Icons.schedule_rounded,
                          size: 16,
                          color: overdue ? palette.danger : palette.labelText,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                duePrimary,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.4,
                                  fontWeight: FontWeight.w600,
                                  color: overdue
                                      ? palette.danger
                                      : palette.titleText,
                                ),
                              ),
                              if (dueSecondary != null) ...[
                                const SizedBox(height: 2),
                                Text(
                                  dueSecondary,
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.4,
                                    color: overdue
                                        ? palette.danger
                                        : palette.labelText,
                                  ),
                                ),
                              ],
                              if (detailError != null && !awaitingDetail) ...[
                                const SizedBox(height: 3),
                                Text(
                                  '详情未获取，点击可重试',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: palette.warning,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: opening
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: palette.accent,
                        ),
                      )
                    : Icon(Icons.chevron_right_rounded, color: palette.chevron),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
