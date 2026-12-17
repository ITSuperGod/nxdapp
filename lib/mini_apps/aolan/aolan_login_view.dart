import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/colors.dart';
import 'aolan_controller.dart';

/// 奥蓝原生登录页：独立账号密码 + 图形验证码。
///
/// 登录信息只保存在本页的输入控制器中，提交后即释放；本机仅持久化会话 Cookie。
class AolanLoginView extends StatefulWidget {
  const AolanLoginView({super.key, required this.controller});

  final AolanController controller;

  @override
  State<AolanLoginView> createState() => _AolanLoginViewState();
}

class _AolanLoginViewState extends State<AolanLoginView> {
  final _account = TextEditingController();
  final _password = TextEditingController();
  final _captcha = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _account.dispose();
    _password.dispose();
    _captcha.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final controller = widget.controller;
    final ok = await controller.login(
      username: _account.text,
      password: _password.text,
      captcha: _captcha.text,
    );
    if (!mounted) return;
    if (ok) {
      _password.clear();
      _captcha.clear();
    } else {
      _captcha.clear();
    }
  }

  void _refreshCaptcha() {
    _captcha.clear();
    unawaited(widget.controller.refreshCaptcha());
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final controller = widget.controller;
    final busy = controller.loggingIn;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        20,
        24,
        20,
        28 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(context),
                const SizedBox(height: 22),
                if (controller.sessionNotice != null) ...[
                  _NoticeBox(
                    icon: Icons.info_outline_rounded,
                    color: palette.warning,
                    text: controller.sessionNotice!,
                  ),
                  const SizedBox(height: 12),
                ],
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: palette.divider),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _account,
                        enabled: !busy,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.username],
                        decoration: const InputDecoration(
                          labelText: '奥蓝账号',
                          hintText: '学号 / 奥蓝账号',
                          prefixIcon: Icon(Icons.badge_outlined),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _password,
                        enabled: !busy,
                        obscureText: _obscurePassword,
                        enableSuggestions: false,
                        autocorrect: false,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.password],
                        decoration: InputDecoration(
                          labelText: '密码',
                          prefixIcon: const Icon(Icons.lock_outline_rounded),
                          suffixIcon: IconButton(
                            tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _captcha,
                              enabled: !busy,
                              textInputAction: TextInputAction.done,
                              maxLength: 8,
                              enableSuggestions: false,
                              autocorrect: false,
                              onSubmitted: (_) {
                                if (!busy) unawaited(_submit());
                              },
                              decoration: const InputDecoration(
                                labelText: '验证码',
                                hintText: '输入右侧字符',
                                counterText: '',
                                prefixIcon: Icon(Icons.verified_user_outlined),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          _CaptchaBox(
                            controller: controller,
                            onTap: _refreshCaptcha,
                          ),
                        ],
                      ),
                      if (controller.captchaError != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          controller.captchaError!,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: palette.danger,
                          ),
                        ),
                      ],
                      if (controller.loginError != null) ...[
                        const SizedBox(height: 14),
                        _NoticeBox(
                          icon: Icons.error_outline_rounded,
                          color: palette.danger,
                          text: controller.loginError!,
                        ),
                      ],
                      const SizedBox(height: 18),
                      SizedBox(
                        height: 48,
                        child: FilledButton(
                          onPressed: busy ? null : () => unawaited(_submit()),
                          child: busy
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                  ),
                                )
                              : const Text('登录'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _buildNote(context),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      children: [
        Container(
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            color: palette.accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Icon(Icons.school_outlined, size: 30, color: palette.accent),
        ),
        const SizedBox(height: 14),
        Text(
          '奥蓝学生管理系统',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            color: palette.titleText,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '使用奥蓝独立账号登录，与统一门户互不影响',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13.5, color: palette.labelText),
        ),
      ],
    );
  }

  Widget _buildNote(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.divider),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.privacy_tip_outlined, size: 18, color: palette.hint),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              '密码仅用于本次登录校验，不会写入磁盘或日志；本机只保存会话 Cookie，'
              '可在进入后随时退出清除。登录成功后直接进入，不会强制要求修改密码。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.55,
                color: palette.labelText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CaptchaBox extends StatelessWidget {
  const _CaptchaBox({required this.controller, required this.onTap});

  final AolanController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final bytes = controller.captchaBytes;
    final loading = controller.captchaLoading;
    return Tooltip(
      message: '看不清？点击刷新验证码',
      child: InkWell(
        onTap: loading ? null : onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 118,
          height: 56,
          margin: const EdgeInsets.only(top: 4),
          decoration: BoxDecoration(
            color: const Color(0xFFF4F6F9),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: palette.divider),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (bytes != null)
                Image.memory(
                  bytes,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.none,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Center(
                    child: Icon(Icons.refresh_rounded, color: palette.hint),
                  ),
                )
              else
                Center(
                  child: loading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        )
                      : Icon(Icons.refresh_rounded, color: palette.accent),
                ),
              if (loading && bytes != null)
                Container(
                  color: Colors.black.withValues(alpha: 0.28),
                  child: const Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoticeBox extends StatelessWidget {
  const _NoticeBox({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: palette.titleText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
