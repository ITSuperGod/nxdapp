/// 一次短信二次认证交互所需的全部内容。
class PortalSmsChallenge {
  const PortalSmsChallenge({this.phone, this.message});

  /// 学校脱敏后的接收号码，例如 `181****3136`；为空表示服务端没有返回。
  final String? phone;

  /// 发送结果或上一次失败原因，用于在弹窗里提示用户。
  final String? message;
}

/// 登录流程需要用户输入一次短信/动态验证码时抛出的信号。
///
/// 它不是失败：调用方应当弹窗收集验证码，再调用 `NuistLogin.submitSmsCode`。
/// 单独一种类型是为了让「等用户输入」的时间不计入网络超时。
class PortalSmsRequired implements Exception {
  const PortalSmsRequired(this.challenge);

  final PortalSmsChallenge challenge;

  @override
  String toString() => 'PortalSmsRequired';
}

/// 全局短信二次认证交互入口。
///
/// 学校统一身份认证对非可信客户端要求多因子认证，纯后台无法完成登录。这里把
/// 请求交给壳层弹出输入框；没有壳层（纯单测、命令行脚本）时返回 null，让登录
/// 以可重试的错误结束，而不是悄悄失败。
class PortalSmsGate {
  PortalSmsGate._();

  static final instance = PortalSmsGate._();

  /// 由壳层设置。返回 null 表示用户取消。
  Future<String?> Function(PortalSmsChallenge challenge)? handler;

  Future<void> _queue = Future.value();

  /// 串行化请求：并发登录只能看到一个验证码框，避免互相覆盖。
  Future<String?> request(PortalSmsChallenge challenge) {
    final result = _queue.then((_) {
      final handler = this.handler;
      if (handler == null) return Future<String?>.value();
      return handler(challenge);
    });
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
