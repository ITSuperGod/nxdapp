import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../auth/portal_captcha.dart';
import '../colors.dart';
import 'miuix_dialog.dart';

/// 会话过期后，后台自动提交已保存的学号密码；学校要求图形验证码时，用这个
/// 对话框只向用户要一次验证码。
///
/// 返回用户输入的验证码；取消或关闭返回 `null`，登录流程会以可重试的
/// `captcha_cancelled` 结束。
Future<String?> showPortalCaptchaDialog(
  BuildContext context,
  PortalCaptchaChallenge challenge,
) => showMiuixDialog<String>(
  context,
  title: '需要图形验证码',
  summary: challenge.message ?? '请输入图片中的字符，用于完成学校统一门户登录。',
  useRootNavigator: true,
  builder: (context, dialog) =>
      _PortalCaptchaForm(challenge: challenge, dialog: dialog),
);

class _PortalCaptchaForm extends StatefulWidget {
  const _PortalCaptchaForm({required this.challenge, required this.dialog});

  final PortalCaptchaChallenge challenge;
  final MiuixDialogController<String> dialog;

  @override
  State<_PortalCaptchaForm> createState() => _PortalCaptchaFormState();
}

class _PortalCaptchaFormState extends State<_PortalCaptchaForm> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final code = _controller.text.trim();
    if (code.isEmpty) {
      setState(() => _error = '请输入图形验证码');
      return;
    }
    widget.dialog.close(code);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final primary = MiuixButtonDefaults.buttonColorsPrimary(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              // 验证码需要浅底深码，图片本身是白底，这里不随深色主题反色。
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: palette.rowDivider),
            ),
            child: Image.memory(
              widget.challenge.image,
              height: 40,
              fit: BoxFit.contain,
              gaplessPlayback: true,
            ),
          ),
        ),
        const SizedBox(height: 12),
        MiuixTextField(
          controller: _controller,
          autofocus: true,
          singleLine: true,
          label: '图形验证码',
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _submit(),
        ),
        if (_error case final message?)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: MiuixButton(
                onPressed: () => widget.dialog.close(null),
                child: const Text('取消'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: MiuixButton(
                colors: primary,
                onPressed: _submit,
                child: const Text('继续'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
