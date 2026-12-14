import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../../../core/auth/cas_session.dart';
import '../../../core/auth/mfa_device.dart';
import '../../../core/auth/nuist_login.dart';
import '../../../core/auth/portal_credentials.dart';
import '../../../core/auth/portal_exceptions.dart';
import '../../../core/auth/portal_http.dart';
import '../../../core/auth/portal_session.dart';
import '../../../core/auth/portal_sms.dart';
import '../../../core/colors.dart';
import '../../../core/logging/app_log.dart';
import '../../../core/navigation/app_navigation.dart';
import '../../../core/ui/miuix_dialog.dart';
import '../../../core/ui/portal_sms_dialog.dart';
import '../../../mini_apps/timetable/timetable_controller.dart';
import 'portal_binding_actions.dart';

/// 「绑定统一门户」页：用学号、密码和图形验证码直接完成一次真实登录。
///
/// 登录成功后把凭据交给 [PortalBindingActions] 存进系统安全存储；之后会话失效
/// 时后台会带着已保存的凭据自动提交，只有门户要求验证码时才再向用户要一次。
class PortalBindPage extends StatefulWidget {
  const PortalBindPage({super.key});

  @override
  State<PortalBindPage> createState() => _PortalBindPageState();
}

class _PortalBindPageState extends State<PortalBindPage> {
  static final _log = AppLog.logger('shell.profile.portal_bind');

  /// 验证登录时落地到的服务；只验证凭据有效，不需要真的打开业务页面。
  static final _service = PortalServices.jwxt;

  final _studentId = TextEditingController();
  final _password = TextEditingController();
  final _captcha = TextEditingController();

  NuistLogin? _login;
  PortalHttp? _http;
  Uint8List? _captchaImage;
  bool _opening = true;
  bool _submitting = false;
  bool _captchaLoading = false;
  String? _error;

  /// 当前绑定会话的代次；重建页面会话或销毁时自增，让在途结果作废。
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void dispose() {
    _generation++;
    _closeHttpClient();
    _studentId.dispose();
    _password.dispose();
    _captcha.dispose();
    super.dispose();
  }

  void _closeHttpClient() {
    final http = _http;
    _http = null;
    http?.dio.close(force: true);
  }

  /// 新建独立会话、打开登录页并取一张验证码。
  ///
  /// 绑定必须用全新的 Cookie 会话：既不能复用已登录状态（否则验证不出正在
  /// 输入的账号密码），也不能把绑定的中间态写进正在使用的会话。
  Future<void> _restart({String? notice}) async {
    final generation = ++_generation;
    _captchaLoading = false;
    _closeHttpClient();
    if (!mounted) return;
    setState(() {
      _opening = true;
      _error = notice;
      _captchaImage = null;
      _login = null;
      _captcha.clear();
    });
    PortalHttp? creating;
    try {
      final http = await _log.operation(
        'binding.client',
        () => CasSession.instance.createBindingClient(),
        fields: const {'stage': 'binding.client'},
      );
      creating = http;
      if (!mounted || generation != _generation) {
        http.dio.close(force: true);
        return;
      }
      creating = null;
      _http = http;
      final fingerprint = await MfaDevice.fingerprint();
      if (!mounted || generation != _generation) return;
      final login = NuistLogin(http: http, deviceFingerprint: fingerprint);
      final landing = await login.open(_service, followServiceRedirects: false);
      if (!mounted || generation != _generation) return;
      // 独立会话里不该有 CASTGC；真出现说明客户端被意外复用，重新来一次。
      if (landing != null) {
        throw const PortalLoginError(
          '登录页状态异常，请重试',
          code: 'binding_session_unexpected',
          stage: 'binding.open',
        );
      }
      final image = await login.fetchCaptcha();
      if (!mounted || generation != _generation) return;
      setState(() {
        _login = login;
        _captchaImage = image;
        _opening = false;
      });
    } catch (error, stackTrace) {
      final pending = creating;
      if (pending != null) pending.dio.close(force: true);
      if (!mounted || generation != _generation) return;
      _closeHttpClient();
      _log.warning(
        'binding.open_failed',
        error: error,
        stackTrace: stackTrace,
        fields: const {'stage': 'binding.open'},
      );
      setState(() {
        _opening = false;
        _error = _messageFor(error, '登录页加载失败，请重试');
      });
    }
  }

  Future<void> _refreshCaptcha({String? notice}) async {
    final login = _login;
    if (login == null) {
      await _restart(notice: notice);
      return;
    }
    if (_captchaLoading) return;
    _captchaLoading = true;
    final generation = _generation;
    try {
      final image = await login.fetchCaptcha();
      if (!mounted || generation != _generation) return;
      setState(() {
        _captchaImage = image;
        _error = notice;
      });
    } catch (error, stackTrace) {
      if (!mounted || generation != _generation) return;
      _log.warning(
        'binding.captcha_failed',
        error: error,
        stackTrace: stackTrace,
        fields: const {'stage': 'binding.captcha'},
      );
      setState(() => _error = _messageFor(error, '验证码加载失败，请重试'));
    } finally {
      if (generation == _generation) _captchaLoading = false;
    }
  }

  String _messageFor(Object error, String fallback) =>
      error is PortalException ? error.message : fallback;

  Future<void> _submit() async {
    if (_submitting) return;
    final studentId = _studentId.text.trim();
    final password = _password.text;
    final code = _captcha.text.trim();
    if (!PortalCredentials.isValidStudentId(studentId)) {
      setState(() => _error = '请输入 6–20 位数字学号');
      return;
    }
    if (password.isEmpty) {
      setState(() => _error = '请输入统一门户密码');
      return;
    }
    if (code.isEmpty) {
      setState(() => _error = '请输入图形验证码');
      return;
    }
    final login = _login;
    if (login == null) {
      await _restart(notice: '登录页尚未就绪，请重新输入');
      return;
    }
    final generation = _generation;
    final credentials = PortalCredentials(
      studentId: studentId,
      password: password,
      savedAt: DateTime.now(),
    );
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final landing = await _log.operation(
        'binding.submit',
        () => _submitWithReauth(login, credentials, code),
        fields: const {'stage': 'binding.submit', 'secret_context': true},
      );
      if (!mounted || generation != _generation) return;
      if (landing.isEmpty) {
        throw const PortalLoginError(
          '登录未完成，请重试',
          code: 'binding_landing_missing',
          stage: 'binding.submit',
        );
      }
      final refreshed = await _log.operation(
        'binding.save',
        () => PortalBindingActions.instance.bind(credentials),
        fields: const {'stage': 'binding.save', 'secret_context': true},
      );
      if (!mounted || generation != _generation) return;
      final timetable = TimetableController.instance;
      final synced = timetable.syncStatus == TimetableSyncStatus.success;
      setState(() => _submitting = false);
      if (!synced) {
        await _showSyncFailure(studentId: studentId, refreshed: refreshed);
        return;
      }
      await showMiuixInfoDialog(
        context,
        title: '绑定成功',
        message: '已把学号 $studentId 的登录凭据保存到本机安全存储，课表已同步。',
        confirmLabel: '完成',
        dismissible: false,
      );
      if (mounted && generation == _generation) {
        AppNavigation.pop(context, true);
      }
    } on PortalCaptchaError catch (error) {
      if (!mounted || generation != _generation) return;
      // 失败页已经下发了新的 execution 和盐，换一张图就能继续。
      _log.info(
        'binding.captcha_rejected',
        fields: const {'stage': 'binding.submit'},
      );
      setState(() {
        _submitting = false;
        _error = error.message;
      });
      await _refreshCaptcha(notice: error.message);
    } on PortalCredentialError catch (error) {
      if (!mounted || generation != _generation) return;
      _log.warning(
        'binding.credentials_rejected',
        fields: const {'stage': 'binding.submit'},
      );
      setState(() {
        _submitting = false;
        _error = error.message;
      });
    } on PortalNetworkError catch (error) {
      if (!mounted || generation != _generation) return;
      _log.warning(
        'binding.network_failed',
        fields: const {'stage': 'binding.submit'},
      );
      setState(() {
        _submitting = false;
        _error = error.message;
      });
    } on PortalLoginError catch (error, stackTrace) {
      if (!mounted || generation != _generation) return;
      _log.warning(
        'binding.login_failed',
        error: error,
        stackTrace: stackTrace,
        fields: const {'stage': 'binding.submit'},
      );
      setState(() {
        _submitting = false;
        _error = error.message;
      });
    } catch (error, stackTrace) {
      if (!mounted || generation != _generation) return;
      _log.warning(
        'binding.submit_failed',
        error: error,
        stackTrace: stackTrace,
        fields: const {'stage': 'binding.submit'},
      );
      setState(() {
        _submitting = false;
        _error = '登录失败，请稍后重试';
      });
    }
  }

  /// 登录被学校拦到二次认证时，弹框收验证码并继续完成登录。
  Future<String> _submitWithReauth(
    NuistLogin login,
    PortalCredentials credentials,
    String captcha,
  ) async {
    try {
      return await login.submit(
        credentials: credentials,
        captcha: captcha,
        followServiceRedirects: false,
      );
    } on PortalSmsRequired catch (signal) {
      var challenge = signal.challenge;
      for (var attempt = 0; attempt < 3; attempt++) {
        if (!mounted) {
          throw const PortalLoginError(
            '页面已关闭，请重新登录',
            code: 'binding_sms_cancelled',
            stage: 'binding.sms',
          );
        }
        final input = await showPortalSmsDialog(context, challenge);
        if (!mounted) {
          throw const PortalLoginError(
            '页面已关闭，请重新登录',
            code: 'binding_sms_cancelled',
            stage: 'binding.sms',
          );
        }
        final code = input?.trim() ?? '';
        if (code.isEmpty) {
          throw const PortalLoginError(
            '已取消二次验证，请稍后重试',
            code: 'reauth_cancelled',
            stage: 'binding.sms',
          );
        }
        try {
          return await login.submitSmsCode(code);
        } on PortalSmsRequired catch (next) {
          challenge = next.challenge;
        }
      }
      throw const PortalLoginError(
        '二次验证码多次输入错误，请稍后再试',
        code: 'reauth_attempts_exceeded',
        stage: 'binding.sms',
      );
    }
  }

  /// 绑定成功但课表没同步下来时，给用户可重试的提示。
  Future<void> _showSyncFailure({
    required String studentId,
    required bool refreshed,
  }) async {
    final timetable = TimetableController.instance;
    final detail = refreshed
        ? _syncFailureMessage(timetable.syncFailure)
        : '部分模块刷新失败，课表还没同步成功。';
    while (true) {
      final retry = await showMiuixConfirmDialog(
        context,
        title: '绑定成功，课表同步失败',
        message: '$detail\n学号 $studentId 的凭据已保存，稍后也可以在课表页手动更新。',
        confirmLabel: '重试同步',
        cancelLabel: '稍后',
      );
      if (!retry || !mounted) {
        if (mounted) AppNavigation.pop(context, true);
        return;
      }
      setState(() => _submitting = true);
      final started = await timetable.onLoginSucceeded();
      if (!mounted) return;
      setState(() => _submitting = false);
      if (started && timetable.syncStatus == TimetableSyncStatus.success) {
        await showMiuixInfoDialog(
          context,
          title: '绑定成功',
          message: '课表已同步完成。',
          confirmLabel: '完成',
          dismissible: false,
        );
        if (mounted) AppNavigation.pop(context, true);
        return;
      }
    }
  }

  String _syncFailureMessage(TimetableSyncFailure failure) => switch (failure) {
    TimetableSyncFailure.network => '网络不可用，课表还没同步成功。',
    TimetableSyncFailure.server => '教务服务暂时不可用，课表还没同步成功。',
    TimetableSyncFailure.sessionExpired => '登录会话未生效，课表还没同步成功。',
    TimetableSyncFailure.unknown || TimetableSyncFailure.none => '课表还没同步成功。',
  };

  static const _privacyHint = '凭据保存在系统安全存储中，只用于登录学校系统，不会上传到第三方服务器。';

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final theme = MiuixTheme.of(context);
    final error = _error;
    final busy = _opening || _submitting;
    return Scaffold(
      appBar: AppBar(title: const Text('绑定统一门户')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Text(
            '登录学校统一身份认证即可绑定。APP 只在本机保存学号密码，'
            '用于会话过期后自动重新登录；只有门户要求图形验证码时才会再问你一次。',
            style: TextStyle(fontSize: 13, height: 1.6, color: palette.hint),
          ),
          const SizedBox(height: 12),
          Material(
            color: palette.surface,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MiuixTextField(
                    controller: _studentId,
                    singleLine: true,
                    keyboardType: TextInputType.number,
                    label: '学号',
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                  ),
                  const SizedBox(height: 12),
                  MiuixTextField(
                    controller: _password,
                    singleLine: true,
                    obscureText: true,
                    label: '统一门户密码',
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                    onSubmitted: (_) => _submit(),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: MiuixTextField(
                          controller: _captcha,
                          singleLine: true,
                          label: '图形验证码',
                          onChanged: (_) {
                            if (_error != null) setState(() => _error = null);
                          },
                          onSubmitted: (_) => _submit(),
                        ),
                      ),
                      const SizedBox(width: 12),
                      _CaptchaImage(
                        image: _captchaImage,
                        loading: _opening,
                        onTap: busy ? null : _refreshCaptcha,
                      ),
                    ],
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      error,
                      style: theme.textStyles.body2.copyWith(
                        color: theme.colors.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  MiuixButton(
                    enabled: !busy,
                    onPressed: _submit,
                    child: Text(_submitting ? '正在登录…' : '登录并绑定'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            _privacyHint,
            style: TextStyle(fontSize: 12, color: palette.hint, height: 1.5),
          ),
          if (_opening)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '正在打开统一身份认证…',
                    style: TextStyle(fontSize: 12, color: palette.hint),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 验证码图片；点击换一张，未加载完成时显示占位。
class _CaptchaImage extends StatelessWidget {
  const _CaptchaImage({
    required this.image,
    required this.loading,
    required this.onTap,
  });

  final Uint8List? image;
  final bool loading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final image = this.image;
    return Tooltip(
      message: '换一张',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 104,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: palette.rowDivider),
          ),
          child: loading
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : image == null
              ? const Icon(Icons.refresh, size: 20)
              : Image.memory(
                  image,
                  width: 96,
                  height: 40,
                  fit: BoxFit.fill,
                  gaplessPlayback: true,
                ),
        ),
      ),
    );
  }
}
