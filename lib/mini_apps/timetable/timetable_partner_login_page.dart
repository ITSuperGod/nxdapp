import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../../core/auth/mfa_device.dart';
import '../../core/auth/nuist_login.dart';
import '../../core/auth/partner_credential_store.dart';
import '../../core/auth/portal_credentials.dart';
import '../../core/auth/portal_exceptions.dart';
import '../../core/auth/portal_session.dart';
import '../../core/auth/portal_sms.dart';
import '../../core/colors.dart';
import '../../core/logging/app_log.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/ui/miuix_dialog.dart';
import '../../core/ui/portal_sms_dialog.dart';
import 'timetable_controller.dart';
import 'timetable_partner_portal.dart';

/// 情侣课表 · 用 TA 的学号密码登录，只负责更新 TA 的课表。
///
/// 走与本机门户绑定完全相同的登录流程（图形验证码 + 二次短信），但会话和凭据
/// 都存在 `partner_` 命名空间里：不会覆盖、也读不到本机自己的登录态。
class TimetablePartnerLoginPage extends StatefulWidget {
  const TimetablePartnerLoginPage({super.key, required this.controller});

  final TimetableController controller;

  @override
  State<TimetablePartnerLoginPage> createState() =>
      _TimetablePartnerLoginPageState();
}

class _TimetablePartnerLoginPageState extends State<TimetablePartnerLoginPage> {
  static final _log = AppLog.logger('timetable.partner_login');

  final _studentId = TextEditingController();
  final _password = TextEditingController();
  final _captcha = TextEditingController();

  NuistLogin? _login;
  Uint8List? _captchaImage;
  bool _opening = true;
  bool _submitting = false;
  bool _persistPassword = true;
  bool _authorized = false;

  /// 登录已通过，但课表还没拉下来；此时按钮变成「重试拉取课表」。
  bool _loggedIn = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void dispose() {
    _studentId.dispose();
    _password.dispose();
    _captcha.dispose();
    super.dispose();
  }

  /// 清掉 TA 的旧会话，重新打开登录页并取一张验证码。
  ///
  /// 只清 Cookie，不动已经保存的凭据：新账号验证失败时，旧课表仍能继续显示。
  Future<void> _restart({String? notice}) async {
    setState(() {
      _opening = true;
      _error = notice;
      _captchaImage = null;
      _login = null;
      _captcha.clear();
    });
    try {
      await TimetablePartnerPortal.signOut();
      final http = await TimetablePartnerPortal.createLoginClient();
      final login = NuistLogin(
        http: http,
        deviceFingerprint: await MfaDevice.fingerprint(),
      );
      final landing = await login.open(
        PortalServices.jwxt,
        followServiceRedirects: false,
      );
      if (landing != null) {
        throw const PortalLoginError(
          '登录页状态异常，请重试',
          code: 'partner_session_unexpected',
          stage: 'partner.open',
        );
      }
      final image = await login.fetchCaptcha();
      if (!mounted) return;
      setState(() {
        _login = login;
        _captchaImage = image;
        _opening = false;
      });
    } catch (error, stackTrace) {
      _log.warning(
        'open_failed',
        error: error,
        stackTrace: stackTrace,
        fields: const {'stage': 'partner.open'},
      );
      if (!mounted) return;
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
    try {
      final image = await login.fetchCaptcha();
      if (!mounted) return;
      setState(() {
        _captchaImage = image;
        _error = notice;
      });
    } catch (error, stackTrace) {
      _log.warning(
        'captcha_failed',
        error: error,
        stackTrace: stackTrace,
        fields: const {'stage': 'partner.captcha'},
      );
      if (!mounted) return;
      setState(() => _error = _messageFor(error, '验证码加载失败，请重试'));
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
      setState(() => _error = '请输入 TA 的 6–20 位数字学号');
      return;
    }
    if (password.isEmpty) {
      setState(() => _error = '请输入 TA 的统一门户密码');
      return;
    }
    if (code.isEmpty) {
      setState(() => _error = '请输入图形验证码');
      return;
    }
    if (!_authorized) {
      setState(() => _error = '请先确认 TA 已知情并同意在这台手机上登录');
      return;
    }
    final login = _login;
    if (login == null) {
      await _restart(notice: '登录页尚未就绪，请重新输入');
      return;
    }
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
      final landing = await _submitWithReauth(login, credentials, code);
      if (!mounted) return;
      if (landing.isEmpty) {
        throw const PortalLoginError(
          '登录未完成，请重试',
          code: 'partner_landing_missing',
          stage: 'partner.submit',
        );
      }
      await PartnerCredentialStore.save(
        credentials,
        persistPassword: _persistPassword,
      );
      _loggedIn = true;
      _log.info(
        'login.completed',
        fields: {'persist_password': _persistPassword},
      );
      await _fetchAndApply();
    } on PortalCaptchaError catch (error) {
      _log.info('captcha_rejected', fields: const {'stage': 'partner.submit'});
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = error.message;
      });
      await _refreshCaptcha(notice: error.message);
    } on PortalCredentialError catch (error) {
      _log.warning(
        'credentials_rejected',
        fields: const {'stage': 'partner.submit'},
      );
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = error.message;
      });
    } on PortalNetworkError catch (error) {
      _log.warning('network_failed', fields: const {'stage': 'partner.submit'});
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = error.message;
      });
    } on PortalLoginError catch (error, stackTrace) {
      _log.warning(
        'login_failed',
        error: error,
        stackTrace: stackTrace,
        fields: const {'stage': 'partner.submit'},
      );
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = error.message;
      });
    } catch (error, stackTrace) {
      _log.warning(
        'submit_failed',
        error: error,
        stackTrace: stackTrace,
        fields: const {'stage': 'partner.submit'},
      );
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = '登录失败，请稍后重试';
      });
    }
  }

  /// 拉一次 TA 的课表并写成情侣课表；失败保留原课表并给出可重试提示。
  Future<void> _fetchAndApply() async {
    if (!mounted) return;
    setState(() => _submitting = true);
    try {
      final snapshot = await TimetablePartnerPortal.fetchCurrentSnapshot();
      final name = widget.controller.coupleScheduleMeta?.name.trim() ?? 'TA的课表';
      final meta = await widget.controller.applyPartnerSnapshot(
        snapshot.toImportResult(),
        name: name.isEmpty ? 'TA的课表' : name,
        alignByDate: widget.controller.coupleAlignByDate,
      );
      await widget.controller.refreshCouplePartnerStatus();
      if (!mounted) return;
      setState(() => _submitting = false);
      await showMiuixInfoDialog(
        context,
        title: '已连接 TA 的课表',
        message:
            '已同步 ${meta.courseCount ?? snapshot.courseCount} 门课程，'
            '之后打开课表页会自动更新。',
        confirmLabel: '完成',
        dismissible: false,
      );
      if (mounted) AppNavigation.pop(context, true);
    } catch (error, stackTrace) {
      _log.warning(
        'fetch_failed',
        error: error,
        stackTrace: stackTrace,
        fields: const {'stage': 'partner.fetch'},
      );
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = error is PortalException
            ? '登录成功，但课表没拉下来：${error.message}'
            : '登录成功，但课表没拉下来，请稍后重试';
      });
    }
  }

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
            code: 'partner_sms_cancelled',
            stage: 'partner.sms',
          );
        }
        final input = await showPortalSmsDialog(context, challenge);
        final code = input?.trim() ?? '';
        if (code.isEmpty) {
          throw const PortalLoginError(
            '已取消二次验证，请稍后重试',
            code: 'reauth_cancelled',
            stage: 'partner.sms',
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
        stage: 'partner.sms',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final busy = _opening || _submitting;
    return Scaffold(
      appBar: AppBar(title: const Text('登录 TA 的账号')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Text(
            '用 TA 的学号密码登录一次，星历只读取 TA 的课表，不会修改任何数据。'
            '登录凭据加密保存在这台手机的系统安全存储里，不上传、不同步到其他设备。',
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
                    key: const Key('tt_partner_student_id'),
                    controller: _studentId,
                    singleLine: true,
                    keyboardType: TextInputType.number,
                    label: 'TA 的学号',
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                  ),
                  const SizedBox(height: 12),
                  MiuixTextField(
                    key: const Key('tt_partner_password'),
                    controller: _password,
                    singleLine: true,
                    obscureText: true,
                    label: 'TA 的统一门户密码',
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
                          key: const Key('tt_partner_captcha'),
                          controller: _captcha,
                          singleLine: true,
                          label: '图形验证码',
                          onSubmitted: (_) => _submit(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _CaptchaBox(
                        image: _captchaImage,
                        loading: _opening,
                        onTap: busy ? null : () => _refreshCaptcha(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    key: const Key('tt_partner_persist_password'),
                    contentPadding: EdgeInsets.zero,
                    value: _persistPassword,
                    onChanged: busy
                        ? null
                        : (v) => setState(() => _persistPassword = v),
                    title: const Text('在本机保存密码，自动更新课表'),
                    subtitle: Text(
                      _persistPassword
                          ? '会话过期后星历可以自己重新登录，不用再找 TA 要验证码。'
                          : '只记住学号和登录状态；会话过期后需要 TA 重新登录一次。',
                      style: TextStyle(fontSize: 12, color: palette.hint),
                    ),
                  ),
                  const Divider(height: 8),
                  CheckboxListTile(
                    key: const Key('tt_partner_authorized'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _authorized,
                    onChanged: busy
                        ? null
                        : (v) => setState(() => _authorized = v ?? false),
                    title: Text(
                      'TA 已知情并同意在这台手机上登录',
                      style: TextStyle(
                        fontSize: 13,
                        color: palette.titleText,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    subtitle: Text(
                      '保存密码意味着这台手机可以登录 TA 的全部校内系统（成绩、一卡通等），'
                      '请先征得同意；不想给密码可以让 TA 发口令导入课表。',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.5,
                        color: palette.warning,
                      ),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      key: const Key('tt_partner_login_error'),
                      style: TextStyle(color: palette.danger, fontSize: 13),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const Key('tt_partner_login_submit'),
                    onPressed: busy
                        ? null
                        : (_loggedIn ? _fetchAndApply : _submit),
                    child: Text(
                      _submitting
                          ? (_loggedIn ? '正在同步课表…' : '正在登录…')
                          : _loggedIn
                          ? '重试拉取课表'
                          : '登录并同步课表',
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '只想试一下？让 TA 在星历里「从口令导入」课表，再把口令发给你，'
            '不需要账号密码也能看到 TA 的课。',
            style: TextStyle(fontSize: 12, height: 1.6, color: palette.hint),
          ),
        ],
      ),
    );
  }
}

/// 验证码图片：点击刷新，加载中显示转圈。
class _CaptchaBox extends StatelessWidget {
  const _CaptchaBox({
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
    return InkWell(
      key: const Key('tt_partner_captcha_image'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 108,
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.pageBg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: palette.divider),
        ),
        child: loading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : image == null
            ? const Icon(Icons.refresh, size: 20)
            : ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.memory(
                  image!,
                  width: 104,
                  height: 44,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
              ),
      ),
    );
  }
}
