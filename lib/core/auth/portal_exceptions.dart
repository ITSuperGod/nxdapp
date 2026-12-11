import '../logging/diagnostic_error.dart';

/// 统一门户登录的异常分层。
///
/// 分几类是为了让 UI 能说人话：网络不通让用户重试，账号密码错误让用户重新
/// 绑定或核对，验证码错误只需换一张再试。混成一个 Exception 就只能提示
/// 「登录失败」。
sealed class PortalException implements Exception, DiagnosticError {
  const PortalException(
    this.message, {
    required this.code,
    this.stage,
    this.cause,
    this.causeStackTrace,
    this.context = const {},
  });

  final String message;
  final String code;
  final String? stage;
  @override
  final Object? cause;
  @override
  final StackTrace? causeStackTrace;
  final Map<String, Object?> context;

  @override
  Map<String, Object?> get diagnosticContext => {
    ...context,
    'reason_code': code,
    'stage': ?stage,
  };

  @override
  String toString() => message;
}

/// 网络层面的失败：超时、连不上、DNS 挂了、校园网没连上。
///
/// 这类失败**不能**推断账号密码已失效，重试即可。
class PortalNetworkError extends PortalException {
  const PortalNetworkError(
    super.message, {
    super.code = 'portal_network_failed',
    super.stage,
    super.cause,
    super.causeStackTrace,
    super.context,
  });
}

/// 凭据不可用：本机没有保存账号密码，或服务端明确拒绝了学号/密码。
///
/// 落到这里等于「需要用户重新绑定或核对账号密码」，UI 不应让用户反复重试。
class PortalCredentialError extends PortalException {
  const PortalCredentialError(
    super.message, {
    super.code = 'portal_credential_failed',
    super.stage,
    super.cause,
    super.causeStackTrace,
    super.context,
  });
}

/// 图形验证码错误：服务端已收到账号密码，只是验证码不对。
///
/// 与 [PortalLoginError] 分开是为了让后台重登流程知道「可以换一张验证码再问
/// 用户」，而不是把整个登录判死。
class PortalCaptchaError extends PortalLoginError {
  const PortalCaptchaError(
    super.message, {
    super.code = 'captcha_rejected',
    super.stage,
    super.cause,
    super.causeStackTrace,
    super.context,
  });
}

/// 其他登录失败：响应结构对不上、service 不正确、跳回认证页等。
class PortalLoginError extends PortalException {
  const PortalLoginError(
    super.message, {
    super.code = 'portal_login_failed',
    super.stage,
    super.cause,
    super.causeStackTrace,
    super.context,
  });
}
