import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/auth/portal_exceptions.dart';
import '../../core/colors.dart';
import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';
import '../../core/network/campus_web_vpn.dart';
import '../../core/network/web_diagnostics.dart';
import 'aolan_controller.dart';
import 'aolan_evaluation.dart';
import 'aolan_models.dart';
import 'aolan_widgets.dart';

enum _EvaluationStage {
  preparing,
  login,
  notice,
  form,
  peerGrid,
  blocked,
  unknown,
  error,
}

/// 奥蓝专用评分页：在隐藏的奥蓝同源 WebView 中读取评分表，原生界面填分并提交。
///
/// 同学互评的姓名、学号与逐项分数只在 WebView 页面内处理，不传回 Dart，
/// 也不写入日志；辅导员/班主任页面只在确认提交时通过同源 DOM 校验总分。
class AolanEvaluationPage extends StatefulWidget {
  const AolanEvaluationPage({
    super.key,
    required this.controller,
    required this.kind,
  });

  final AolanController controller;
  final AolanEvaluationKind kind;

  @override
  State<AolanEvaluationPage> createState() => _AolanEvaluationPageState();
}

class _AolanEvaluationPageState extends State<AolanEvaluationPage> {
  static final _log = AppLog.logger('mini_apps.aolan.evaluation');

  late final WebViewController _web;
  late final WebDiagnostics _diagnostics;
  late final CampusWebVpnLease _vpn;
  late final String _origin;

  bool _disposed = false;
  bool _preparing = true;
  bool _reading = false;
  bool _readPending = false;
  bool _working = false;
  bool _submitted = false;
  bool _expiredReported = false;

  _EvaluationStage _stage = _EvaluationStage.preparing;
  AolanEvaluationForm? _form;
  AolanPeerProgress? _peer;
  List<TextEditingController> _scoreControllers = const [];
  String? _fatalError;
  String? _actionError;
  String? _info;
  Timer? _afterActionTimer;

  @override
  void initState() {
    super.initState();
    _origin = Uri.parse('http://${CampusHosts.aolan}').origin;
    // 奥蓝站点需要经校园 VPN 访问；离开本页时 release 会恢复下层页面代理。
    _vpn = CampusWebVpn.instance.register(
      useCampusVpn: true,
      onLost: (error) {
        if (!mounted || _disposed) return;
        setState(() {
          _fatalError = error.message;
          _preparing = false;
          _stage = _EvaluationStage.error;
        });
      },
    );
    _web = WebViewController();
    _diagnostics = WebDiagnostics(
      _web,
      scope: 'mini_apps.aolan.evaluation_web',
    );
    _web
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (url) {
            _diagnostics.pageStarted(url);
          },
          onPageFinished: (url) async {
            await _diagnostics.pageFinished(url);
            if (_disposed || !mounted) return;
            final uri = Uri.tryParse(url);
            if (uri == null || !_isAllowedUrl(uri)) return;
            await _readState();
          },
          onWebResourceError: _diagnostics.resourceError,
          onHttpError: _diagnostics.httpError,
          onNavigationRequest: (request) {
            if (!request.isMainFrame) return NavigationDecision.navigate;
            final uri = Uri.tryParse(request.url);
            if (uri != null && _isAllowedUrl(uri)) {
              return NavigationDecision.navigate;
            }
            return NavigationDecision.prevent;
          },
        ),
      )
      ..setOnJavaScriptAlertDialog((request) async {
        await _showPageAlert(request.message);
      })
      ..setOnJavaScriptConfirmDialog((request) async {
        return _showPageConfirm(request.message);
      })
      ..setOnJavaScriptTextInputDialog((request) async {
        return _showPagePrompt(request.message, request.defaultText);
      });
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    _disposed = true;
    _afterActionTimer?.cancel();
    _disposeScoreControllers();
    unawaited(_vpn.release());
    _diagnostics.dispose();
    super.dispose();
  }

  bool _isAllowedUrl(Uri uri) {
    if (uri.scheme != 'http' && uri.scheme != 'https') return false;
    return uri.host.toLowerCase() == CampusHosts.aolan.toLowerCase();
  }

  Future<void> _bootstrap() async {
    try {
      await _diagnostics.attach();
    } catch (error, stackTrace) {
      _log.warning(
        'capture.attach_failed',
        error: error,
        stackTrace: stackTrace,
        fields: {'kind': widget.kind.name},
      );
    }
    if (_disposed || !mounted) return;
    setState(() {
      _preparing = true;
      _fatalError = null;
      _expiredReported = false;
      _stage = _EvaluationStage.preparing;
    });
    try {
      await _vpn.prepare();
      await _injectCookies();
      if (_disposed || !mounted) return;
      setState(() {
        _preparing = false;
      });
      await _web.loadRequest(aolanEvaluationPageUri(widget.kind));
    } on PortalException catch (error) {
      if (_disposed || !mounted) return;
      setState(() {
        _preparing = false;
        _fatalError = error.message;
        _stage = _EvaluationStage.error;
      });
    } catch (error, stackTrace) {
      _log.warning(
        'page.load_failed',
        error: error,
        stackTrace: stackTrace,
        fields: {'kind': widget.kind.name},
      );
      if (_disposed || !mounted) return;
      setState(() {
        _preparing = false;
        _fatalError = '评分页面加载失败，请检查网络后重试';
        _stage = _EvaluationStage.error;
      });
    }
  }

  Future<void> _injectCookies() async {
    final cookies = await widget.controller.sessionCookiesForWebView();
    if (cookies.isEmpty) return;
    final manager = WebViewCookieManager();
    for (final cookie in cookies) {
      await manager.setCookie(
        WebViewCookie(
          name: cookie.name,
          value: cookie.value,
          domain: cookie.domain ?? CampusHosts.aolan,
          path: cookie.path ?? '/',
        ),
      );
    }
  }

  Future<void> _reloadPage() async {
    if (_preparing || _working) return;
    setState(() {
      _stage = _EvaluationStage.preparing;
      _fatalError = null;
      _actionError = null;
      _info = null;
      _submitted = false;
      _expiredReported = false;
      _form = null;
      _peer = null;
      _disposeScoreControllers();
    });
    try {
      await _web.loadRequest(aolanEvaluationPageUri(widget.kind));
    } catch (error, stackTrace) {
      _log.warning(
        'page.reload_failed',
        error: error,
        stackTrace: stackTrace,
        fields: {'kind': widget.kind.name},
      );
      if (_disposed || !mounted) return;
      setState(() {
        _fatalError = '评分页面加载失败，请检查网络后重试';
        _stage = _EvaluationStage.error;
      });
    }
  }

  Future<void> _readState() async {
    if (_disposed || !mounted) return;
    if (_reading) {
      _readPending = true;
      return;
    }
    _reading = true;
    try {
      final raw = await _web.runJavaScriptReturningResult(
        AolanEvaluationScript.command('read', origin: _origin),
      );
      final result = AolanEvaluationScript.decode(raw);
      if (_disposed || !mounted) return;
      _applyPageState(result);
    } catch (error, stackTrace) {
      _log.warning(
        'read.failed',
        error: error,
        stackTrace: stackTrace,
        fields: {'kind': widget.kind.name, 'stage': _stage.name},
      );
      if (!_disposed && mounted) {
        setState(() {
          _actionError = '读取评分页面失败，请稍后点击右上角刷新重试';
        });
      }
    } finally {
      _reading = false;
      if (_readPending && !_disposed && mounted) {
        _readPending = false;
        unawaited(_readState());
      }
    }
  }

  void _applyPageState(Map<String, dynamic> result) {
    final page = (result['page'] ?? '').toString();
    switch (page) {
      case 'login':
        if (!_expiredReported) {
          _expiredReported = true;
          widget.controller.reportSessionExpired('奥蓝登录状态已失效，请重新登录');
        }
        _setStage(_EvaluationStage.login);
      case 'notice':
        _setStage(_EvaluationStage.notice);
      case 'form':
        if (widget.kind == AolanEvaluationKind.peer) {
          _setStage(_EvaluationStage.unknown);
          return;
        }
        final raw = result['form'];
        if (raw is! Map) {
          _setStage(_EvaluationStage.unknown);
          return;
        }
        try {
          final form = AolanEvaluationForm.fromJson(
            Map<String, dynamic>.from(raw),
          );
          if (form.kind != widget.kind) {
            _setStage(_EvaluationStage.unknown);
            return;
          }
          _applyForm(form);
        } on FormatException {
          _setStage(_EvaluationStage.unknown);
        }
      case 'peerGrid':
        if (widget.kind != AolanEvaluationKind.peer) {
          _setStage(_EvaluationStage.unknown);
          return;
        }
        try {
          final peer = AolanPeerProgress.fromJson(result);
          _applyPeer(peer);
        } on FormatException {
          _setStage(_EvaluationStage.unknown);
        }
      case 'blocked':
        _setStage(_EvaluationStage.blocked);
      default:
        _setStage(_EvaluationStage.unknown);
    }
  }

  void _setStage(_EvaluationStage stage) {
    if (!mounted || _disposed) return;
    final leavingForm = _form != null && stage != _EvaluationStage.form;
    setState(() {
      _stage = stage;
      _preparing = false;
      _working = false;
      if (leavingForm) {
        _form = null;
        _disposeScoreControllers();
      }
      if (stage != _EvaluationStage.peerGrid) _peer = null;
      if (stage != _EvaluationStage.form &&
          stage != _EvaluationStage.peerGrid) {
        _submitted = false;
      }
    });
  }

  void _applyForm(AolanEvaluationForm form) {
    final previous = _form;
    final sameSignature = previous?.signature == form.signature;
    final oldControllers = _scoreControllers;
    final reuse =
        sameSignature && oldControllers.length == form.criteria.length;
    final controllers = <TextEditingController>[];
    for (var i = 0; i < form.criteria.length; i++) {
      final text = form.criteria[i].current?.toString() ?? '';
      if (reuse) {
        final controller = oldControllers[i];
        if (controller.text != text) controller.text = text;
        controllers.add(controller);
      } else {
        controllers.add(TextEditingController(text: text));
      }
    }
    if (!reuse) {
      for (final controller in oldControllers) {
        controller.dispose();
      }
      // 页面结构变化后允许重新提交。
      if (!sameSignature) _submitted = false;
    }
    if (!mounted || _disposed) {
      for (final controller in controllers) {
        controller.dispose();
      }
      return;
    }
    setState(() {
      _stage = _EvaluationStage.form;
      _preparing = false;
      _working = false;
      _form = form;
      _scoreControllers = controllers;
    });
  }

  void _applyPeer(AolanPeerProgress peer) {
    if (!mounted || _disposed) return;
    final previous = _peer;
    final signatureChanged =
        previous != null && previous.signature != peer.signature;
    setState(() {
      _stage = _EvaluationStage.peerGrid;
      _preparing = false;
      _working = false;
      _peer = peer;
      if (signatureChanged) _submitted = false;
    });
  }

  Future<Map<String, dynamic>> _invoke(
    String action, {
    Map<String, dynamic>? data,
  }) async {
    final raw = await _web.runJavaScriptReturningResult(
      AolanEvaluationScript.command(action, origin: _origin, data: data),
    );
    return AolanEvaluationScript.decode(raw);
  }

  Future<void> _nextStep() async {
    if (_working) return;
    setState(() {
      _working = true;
      _actionError = null;
      _info = null;
    });
    try {
      final result = await _invoke('next');
      if (_disposed || !mounted) return;
      if (result['ok'] != true) {
        setState(() => _actionError = '未找到页面上的下一步入口，请点击右上角刷新重试');
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (_disposed || !mounted) return;
      await _readState();
    } catch (error, stackTrace) {
      _log.warning(
        'next.failed',
        error: error,
        stackTrace: stackTrace,
        fields: {'kind': widget.kind.name},
      );
      if (!_disposed && mounted) {
        setState(() => _actionError = '进入评分页失败，请点击右上角刷新重试');
      }
    } finally {
      if (!_disposed && mounted) {
        setState(() => _working = false);
      }
    }
  }

  void _fillMaximum() {
    final form = _form;
    if (form == null || _scoreControllers.length != form.criteria.length) {
      return;
    }
    setState(() {
      _actionError = null;
      _info = null;
      for (var i = 0; i < form.criteria.length; i++) {
        _scoreControllers[i].text = form.criteria[i].max.toString();
      }
    });
  }

  Future<void> _distributeDialog() async {
    final form = _form;
    if (form == null || _working) return;
    final input = TextEditingController();
    String? error;
    final total = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            void confirm() {
              final value = int.tryParse(input.text.trim());
              if (value == null || value < 0 || value > form.maximum) {
                setDialogState(() => error = '请输入 0 到 ${form.maximum} 之间的整数');
                return;
              }
              Navigator.of(dialogContext).pop(value);
            }

            return AlertDialog(
              title: const Text('按总分分配'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('将按各评分项满分的比例分配总分，每项不超过满分（合计 ${form.maximum} 分）。'),
                  const SizedBox(height: 12),
                  TextField(
                    controller: input,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    maxLength: 4,
                    decoration: InputDecoration(
                      labelText: '目标总分',
                      counterText: '',
                      errorText: error,
                      border: const OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => confirm(),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('取消'),
                ),
                FilledButton(onPressed: confirm, child: const Text('分配')),
              ],
            );
          },
        );
      },
    );
    input.dispose();
    if (total == null || !mounted || _disposed) return;
    final scores = form.distribute(total);
    if (scores.length != _scoreControllers.length) return;
    setState(() {
      _actionError = null;
      _info = null;
      for (var i = 0; i < scores.length; i++) {
        _scoreControllers[i].text = scores[i].toString();
      }
    });
  }

  List<int>? _collectScores(AolanEvaluationForm form) {
    if (_scoreControllers.length != form.criteria.length) return null;
    final scores = <int>[];
    for (var i = 0; i < form.criteria.length; i++) {
      final text = _scoreControllers[i].text.trim();
      if (!RegExp(r'^\d{1,3}$').hasMatch(text)) return null;
      final value = int.parse(text);
      if (value < 0 || value > form.criteria[i].max) return null;
      scores.add(value);
    }
    return scores;
  }

  int? _enteredTotal(AolanEvaluationForm form) {
    final scores = _collectScores(form);
    if (scores == null) return null;
    return scores.fold<int>(0, (sum, value) => sum + value);
  }

  Future<void> _submitForm() async {
    final form = _form;
    if (form == null || _working || _submitted) return;
    if (!form.canSubmit) {
      setState(() => _actionError = '未识别到完整的评分表或保存按钮，请点击右上角刷新后重试');
      return;
    }
    final scores = _collectScores(form);
    if (scores == null) {
      setState(() => _actionError = '请为每一项填写 0 到对应满分之间的整数');
      return;
    }
    final total = scores.fold<int>(0, (sum, value) => sum + value);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('确认提交打分'),
        content: Text(
          '${form.kind.label}\n'
          '学期：${form.term}\n'
          '评分对象：${form.target}\n'
          '本次总分：$total / ${form.maximum}\n\n'
          '提交后将覆盖该评分表在奥蓝中的原有分数。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认提交'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _disposed) return;
    setState(() {
      _working = true;
      _actionError = null;
      _info = null;
    });
    try {
      final previous = [for (final item in form.criteria) item.current];
      final payload = {
        'signature': form.signature,
        'previous': previous,
        'scores': scores,
      };
      final applied = await _invoke('apply', data: payload);
      if (_disposed || !mounted) return;
      if (applied['ok'] != true) {
        setState(() => _actionError = '评分页面内容已变化，请点击右上角刷新后重新填写');
        unawaited(_readState());
        return;
      }
      if (applied['canSubmit'] != true) {
        setState(() => _actionError = '页面总分或保存按钮校验未通过，请刷新后核实总分');
        unawaited(_readState());
        return;
      }
      final submitted = await _invoke(
        'submit',
        data: {'signature': form.signature, 'scores': scores},
      );
      if (_disposed || !mounted) return;
      if (submitted['ok'] != true) {
        setState(() => _actionError = '提交前校验未通过，请点击右上角刷新后重试');
        unawaited(_readState());
        return;
      }
      _log.info(
        'submit.clicked',
        fields: {
          'kind': widget.kind.name,
          'criterion_count': form.criteria.length,
        },
      );
      setState(() {
        _submitted = true;
        _info = '已点击保存，正在确认结果…';
      });
      _scheduleReadAfterSubmit();
    } catch (error, stackTrace) {
      _log.warning(
        'submit.failed',
        error: error,
        stackTrace: stackTrace,
        fields: {'kind': widget.kind.name},
      );
      if (!_disposed && mounted) {
        setState(() => _actionError = '提交打分失败，请点击右上角刷新后重试');
      }
    } finally {
      if (!_disposed && mounted) {
        setState(() => _working = false);
      }
    }
  }

  Future<void> _peerFillMaximum() async {
    final peer = _peer;
    if (peer == null || _working || _submitted || peer.filled) return;
    setState(() {
      _working = true;
      _actionError = null;
      _info = null;
    });
    try {
      final result = await _invoke(
        'peerMax',
        data: {'signature': peer.signature},
      );
      if (_disposed || !mounted) return;
      if (result['ok'] != true) {
        setState(() => _actionError = '互评表已变化，请点击右上角刷新后重试');
        unawaited(_readState());
        return;
      }
      _log.info('peer.fill_max', fields: {'count': peer.count});
      setState(() => _info = '已填入满分，请确认后提交。');
      await _readState();
    } catch (error, stackTrace) {
      _log.warning(
        'peer.fill_max.failed',
        error: error,
        stackTrace: stackTrace,
      );
      if (!_disposed && mounted) {
        setState(() => _actionError = '填入满分失败，请点击右上角刷新后重试');
      }
    } finally {
      if (!_disposed && mounted) {
        setState(() => _working = false);
      }
    }
  }

  Future<void> _peerSubmit() async {
    final peer = _peer;
    if (peer == null || _working || _submitted) return;
    if (!peer.ready) {
      setState(() => _actionError = '请先点击「一键填满分」，确认所有评分项均在有效范围内');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('确认提交同学互评'),
        content: Text(
          '学期：${peer.term}\n'
          '评分人数：${peer.count} 位同学\n'
          '每人满分：${peer.total} 分\n\n'
          '提交后将保存当前全部评分，如需修改可在奥蓝原页面重新打分。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认提交'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _disposed) return;
    setState(() {
      _working = true;
      _actionError = null;
      _info = null;
    });
    try {
      final result = await _invoke(
        'peerSubmit',
        data: {'signature': peer.signature},
      );
      if (_disposed || !mounted) return;
      if (result['ok'] != true) {
        setState(() => _actionError = '互评表内容或分数已变化，请点击右上角刷新后重试');
        unawaited(_readState());
        return;
      }
      _log.info('peer.submit.clicked', fields: {'count': peer.count});
      setState(() {
        _submitted = true;
        _info = '已点击保存，正在确认结果…';
      });
      _scheduleReadAfterSubmit();
    } catch (error, stackTrace) {
      _log.warning('peer.submit.failed', error: error, stackTrace: stackTrace);
      if (!_disposed && mounted) {
        setState(() => _actionError = '提交同学互评失败，请点击右上角刷新后重试');
      }
    } finally {
      if (!_disposed && mounted) {
        setState(() => _working = false);
      }
    }
  }

  void _scheduleReadAfterSubmit() {
    _afterActionTimer?.cancel();
    _afterActionTimer = Timer(const Duration(milliseconds: 1300), () {
      if (_disposed || !mounted) return;
      unawaited(_readForSubmitResult());
    });
  }

  Future<void> _readForSubmitResult() async {
    await _readState();
    if (_disposed || !mounted) return;
    if (_submitted) {
      setState(() {
        _info = '已点击保存；如页面分数仍未更新，请点击右上角刷新确认。';
      });
    }
  }

  bool _isSuccessMessage(String message) {
    final text = message.replaceAll(RegExp(r'\s+'), '');
    if (text.isEmpty) return false;
    if (RegExp(r'失败|错误|不能|无法|无效|不正确').hasMatch(text)) return false;
    return RegExp(r'成功|已保存|保存完成|提交完成|操作完成').hasMatch(text);
  }

  Future<void> _showPageAlert(String message) async {
    if (!mounted || _disposed) return;
    final success = _isSuccessMessage(message);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('奥蓝提示'),
        content: Text(message.trim().isEmpty ? '页面已返回提示。' : message.trim()),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
    if (success && !_disposed && mounted) {
      setState(() {
        _submitted = true;
        _info = '已提交并保存；如需重新打分，请点击右上角刷新。';
      });
    }
  }

  Future<bool> _showPageConfirm(String message) async {
    if (!mounted || _disposed) return false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('奥蓝提示'),
        content: Text(message.trim().isEmpty ? '是否继续当前操作？' : message.trim()),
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
    return confirmed ?? false;
  }

  Future<String> _showPagePrompt(String message, String? defaultValue) async {
    if (!mounted || _disposed) return '';
    final controller = TextEditingController(text: defaultValue ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('奥蓝提示'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (message.trim().isNotEmpty) ...[
              Text(message.trim()),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(''),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result ?? '';
  }

  void _disposeScoreControllers() {
    for (final controller in _scoreControllers) {
      controller.dispose();
    }
    _scoreControllers = const [];
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(
        title: Text('${widget.kind.label}打分'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _preparing || _working ? null : _reloadPage,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Stack(
        children: [
          // WebView 保持在前台树中执行页面脚本，但始终被不透明原生界面遮住；
          // 同学互评的姓名、学号和分数不会出现在可见页面上。
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Opacity(
                  opacity: 0,
                  child: WebViewWidget(controller: _web),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: Container(
              color: palette.pageBg,
              child: _buildContent(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final palette = AppPalette.of(context);
    if (_preparing) {
      return const AolanLoadingView(label: '正在加载评分页面…');
    }
    switch (_stage) {
      case _EvaluationStage.error:
        return AolanStateView(
          icon: Icons.wifi_off_rounded,
          title: '评分页面不可用',
          message: _fatalError ?? '请检查网络或校园 VPN 后重试。',
          actionLabel: '重试',
          onAction: () => unawaited(_bootstrap()),
        );
      case _EvaluationStage.login:
        return AolanStateView(
          icon: Icons.lock_outline_rounded,
          title: '需要重新登录奥蓝',
          message: '登录状态已失效，请返回奥蓝首页重新登录后再来打分。',
          actionLabel: '返回',
          onAction: () => Navigator.of(context).maybePop(),
        );
      case _EvaluationStage.notice:
        return Column(
          children: [
            if (_working)
              LinearProgressIndicator(
                minHeight: 2,
                color: palette.accent,
                backgroundColor: palette.divider,
              ),
            Expanded(
              child: AolanStateView(
                icon: Icons.fact_check_outlined,
                title: '请先确认评分说明',
                message: '请按奥蓝页面上的说明核对评分对象与要求，确认后进入评分表。',
                actionLabel: _working ? '正在进入…' : '已阅读，下一步',
                onAction: _working ? null : () => unawaited(_nextStep()),
              ),
            ),
          ],
        );
      case _EvaluationStage.blocked:
        return AolanStateView(
          icon: Icons.report_gmailerrorred_outlined,
          title: '暂未找到可打分的评分表',
          message: '可能尚未开放评分、已经提交或页面结构已变化，请刷新后重试。',
          actionLabel: '刷新',
          onAction: () => unawaited(_reloadPage()),
        );
      case _EvaluationStage.unknown:
        return AolanStateView(
          icon: Icons.help_outline_rounded,
          title: '评分页面内容无法识别',
          message: _actionError ?? '页面可能尚未加载完成或结构已变化，请刷新后重试。',
          actionLabel: '刷新',
          onAction: () => unawaited(_reloadPage()),
        );
      case _EvaluationStage.form:
        final form = _form;
        if (form == null) {
          return const AolanLoadingView(label: '正在读取评分表…');
        }
        return _buildForm(context, form);
      case _EvaluationStage.peerGrid:
        final peer = _peer;
        if (peer == null) {
          return const AolanLoadingView(label: '正在读取互评表…');
        }
        return _buildPeer(context, peer);
      case _EvaluationStage.preparing:
        return const AolanLoadingView(label: '正在加载评分页面…');
    }
  }

  Widget _buildFeedback(AppPalette palette) {
    final children = <Widget>[];
    if (_actionError != null) {
      children.add(
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: palette.danger.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 18,
                color: palette.danger,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _actionError!,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: palette.titleText,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (_info != null) {
      children.add(
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: palette.accent.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, size: 18, color: palette.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _info!,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: palette.titleText,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (children.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          children[i],
        ],
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _buildForm(BuildContext context, AolanEvaluationForm form) {
    final palette = AppPalette.of(context);
    final enteredTotal = _enteredTotal(form);
    return Column(
      children: [
        if (_working)
          LinearProgressIndicator(
            minHeight: 2,
            color: palette.accent,
            backgroundColor: palette.divider,
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: palette.divider),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      form.kind.label,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '学期：${form.term}',
                      style: TextStyle(fontSize: 13, color: palette.labelText),
                    ),
                    Text(
                      '评分对象：${form.target}',
                      style: TextStyle(fontSize: 13, color: palette.labelText),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '当前总分：${enteredTotal ?? '未填完整'} / ${form.maximum}',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: palette.accent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (!form.canSubmit) ...[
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
                          '未识别到完整的评分对象、总分或保存按钮，当前不能自动提交，请刷新后重试。',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: palette.titleText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              _buildFeedback(palette),
              for (var i = 0; i < form.criteria.length; i++) ...[
                _CriterionCard(
                  index: i + 1,
                  criterion: form.criteria[i],
                  controller: _scoreControllers.length == form.criteria.length
                      ? _scoreControllers[i]
                      : null,
                  enabled: !_working && !_submitted,
                  onChanged: () => setState(() {}),
                ),
                const SizedBox(height: 10),
              ],
              const SizedBox(height: 2),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  OutlinedButton.icon(
                    onPressed: _working || _submitted ? null : _fillMaximum,
                    icon: const Icon(Icons.done_all_rounded),
                    label: const Text('一键满分'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _working || _submitted
                        ? null
                        : () => unawaited(_distributeDialog()),
                    icon: const Icon(Icons.calculate_outlined),
                    label: const Text('按总分分配'),
                  ),
                  FilledButton.icon(
                    onPressed: _working || _submitted || !form.canSubmit
                        ? null
                        : () => unawaited(_submitForm()),
                    icon: const Icon(Icons.send_rounded),
                    label: Text(_submitted ? '已提交' : '提交打分'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '分数通过奥蓝原生页面保存；提交前会再次校验页面结构、当前分数与总分。',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: palette.hint,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPeer(BuildContext context, AolanPeerProgress peer) {
    final palette = AppPalette.of(context);
    final status = peer.filled
        ? '已全部填入满分'
        : peer.ready
        ? '评分项均已填写且在有效范围内'
        : '尚未填满或仍有空项/越界分数';
    return Column(
      children: [
        if (_working)
          LinearProgressIndicator(
            minHeight: 2,
            color: palette.accent,
            backgroundColor: palette.divider,
          ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: palette.divider),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '同学互评',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '学期：${peer.term}',
                      style: TextStyle(fontSize: 13, color: palette.labelText),
                    ),
                    Text(
                      '评分人数：${peer.count} 位同学',
                      style: TextStyle(fontSize: 13, color: palette.labelText),
                    ),
                    Text(
                      '每人满分：${peer.total} 分',
                      style: TextStyle(fontSize: 13, color: palette.labelText),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '当前状态：$status',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: peer.ready ? palette.success : palette.accent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: palette.accent.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.privacy_tip_outlined,
                      size: 18,
                      color: palette.accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '为保护同学隐私，本页不展示姓名、学号与逐项分数。可一键将全部评分项填为满分，确认无误后再提交保存。',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.5,
                          color: palette.titleText,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _buildFeedback(palette),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  OutlinedButton.icon(
                    onPressed: _working || _submitted || peer.filled
                        ? null
                        : () => unawaited(_peerFillMaximum()),
                    icon: const Icon(Icons.done_all_rounded),
                    label: Text(peer.filled ? '已填满分' : '一键填满分'),
                  ),
                  FilledButton.icon(
                    onPressed: _working || _submitted || !peer.ready
                        ? null
                        : () => unawaited(_peerSubmit()),
                    icon: const Icon(Icons.send_rounded),
                    label: Text(_submitted ? '已提交' : '确认提交'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '提交只会在奥蓝页面内点击原生保存按钮；若页面结构或评分项超出上限会自动中止。',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: palette.hint,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CriterionCard extends StatelessWidget {
  const _CriterionCard({
    required this.index,
    required this.criterion,
    required this.controller,
    required this.enabled,
    required this.onChanged,
  });

  final int index;
  final AolanEvaluationCriterion criterion;
  final TextEditingController? controller;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: palette.surface,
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
                Text(
                  '$index. ${criterion.title}',
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                    color: palette.titleText,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '满分 ${criterion.max} 分',
                  style: TextStyle(fontSize: 12, color: palette.hint),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 82,
            child: TextField(
              controller: controller,
              enabled: enabled,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 3,
              textAlign: TextAlign.center,
              decoration: InputDecoration(
                hintText: '0-${criterion.max}',
                counterText: '',
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 10,
                ),
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => onChanged(),
            ),
          ),
        ],
      ),
    );
  }
}
