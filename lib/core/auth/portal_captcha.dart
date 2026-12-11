import 'dart:typed_data';

/// 一次图形验证码交互所需的全部内容。
class PortalCaptchaChallenge {
  const PortalCaptchaChallenge({required this.image, this.message});

  /// 服务端下发的验证码图片（JPEG）。
  final Uint8List image;

  /// 上一次失败的原因，例如「验证码错误」，用于在弹窗里提示用户。
  final String? message;
}

/// 全局验证码交互入口。
///
/// 会话过期后 CAS 仍要求输入验证码，纯后台无法完成登录。这里把请求交给壳层
/// 弹出对话框；没有壳层（纯单测、命令行脚本）时返回 null，让登录以可重试的
/// 错误结束，而不是悄悄失败。
class PortalCaptchaGate {
  PortalCaptchaGate._();

  static final instance = PortalCaptchaGate._();

  /// 由壳层设置。返回 null 表示用户取消。
  Future<String?> Function(PortalCaptchaChallenge challenge)? handler;

  Future<void> _queue = Future.value();

  /// 串行化请求：多个模块同时撞上会话失效时只弹一个框。
  Future<String?> request(PortalCaptchaChallenge challenge) {
    final result = _queue.then((_) {
      final handler = this.handler;
      if (handler == null) return Future<String?>.value();
      return handler(challenge);
    });
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
