import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../auth/portal_sms.dart';
import '../colors.dart';
import 'miuix_dialog.dart';

/// 学校统一身份认证要求二次认证时，用这个对话框向用户要一次动态验证码。
///
/// 返回用户输入的验证码；取消或关闭返回 `null`，登录流程会以可重试的
/// `reauth_cancelled` 结束。
Future<String?> showPortalSmsDialog(
  BuildContext context,
  PortalSmsChallenge challenge,
) => showMiuixDialog<String>(
  context,
  title: '需要二次验证',
  summary:
      challenge.message ??
      (challenge.phone == null
          ? '学校统一身份认证要求二次验证，请输入收到的验证码。'
          : '验证码已发送至 ${challenge.phone}，请输入收到的验证码。'),
  useRootNavigator: true,
  builder: (context, dialog) =>
      _PortalSmsForm(challenge: challenge, dialog: dialog),
);

class _PortalSmsForm extends StatefulWidget {
  const _PortalSmsForm({required this.challenge, required this.dialog});

  final PortalSmsChallenge challenge;
  final MiuixDialogController<String> dialog;

  @override
  State<_PortalSmsForm> createState() => _PortalSmsFormState();
}

class _PortalSmsFormState extends State<_PortalSmsForm> {
  static const _maxLength = 6;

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
      setState(() => _error = '请输入验证码');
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
        MiuixTextField(
          controller: _controller,
          autofocus: true,
          singleLine: true,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          label: '验证码',
          onChanged: (value) {
            if (value.length > _maxLength) {
              _controller.value = TextEditingValue(
                text: value.substring(0, _maxLength),
                selection: const TextSelection.collapsed(offset: _maxLength),
              );
            }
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
        const SizedBox(height: 4),
        Text(
          '取消后本次同步会中止，稍后可重新同步。',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: palette.hint),
        ),
      ],
    );
  }
}
