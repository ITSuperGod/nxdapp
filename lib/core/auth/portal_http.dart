import 'package:dio/dio.dart';

import '../logging/diagnostic_error.dart';
import '../logging/diagnostic_redactor.dart';
import 'aia_trust.dart';
import 'campus_transport.dart';
import 'service_auth_spec.dart';

/// 门户登录相关的兼容日志出口，由 [PortalSession] 接到统一日志入口。
///
/// 做成可注入而不是直接 import flutter：让 nuist_login / portal_http 保持纯
/// Dart，能在桌面用 `dart run` 直接对着真实门户跑验证脚本，不用起模拟器。
/// 新代码应优先记录结构化事件；该出口仅用于仍需保持纯 Dart 的登录实现。
void Function(String message)? portalLogger;

/// 结构化门户日志出口，应用启动时接到统一日志层。
void Function(String event, Map<String, Object?>? fields)? portalEventLogger;

/// 记录稳定事件；纯 Dart 验证环境的旧出口仅接收事件名。
///
/// 传入 [error] 时会把异常类型、脱敏后的原因链与原始堆栈写入
/// `error_type` / `error_chain` 字段，与统一日志出口直接记录异常的结构一致，
/// 从而让保持纯 Dart 的登录层也能保留完整原因链。
void portalLog(
  String event, {
  Map<String, Object?>? fields,
  Object? error,
  StackTrace? stackTrace,
  bool secretContext = false,
}) {
  var resolvedFields = fields;
  if (error != null) {
    resolvedFields = {
      ...?fields,
      'error_type': error.runtimeType.toString(),
      'error_chain': _portalErrorChain(
        error,
        stackTrace,
        secretContext: secretContext,
      ),
    };
  }
  portalEventLogger?.call(event, resolvedFields);
  portalLogger?.call('[portal] $event');
}

List<Map<String, Object?>> _portalErrorChain(
  Object error,
  StackTrace? stackTrace, {
  bool secretContext = false,
}) {
  final chain = <Map<String, Object?>>[];
  final seen = Set<Object>.identity();
  Object? current = error;
  var stack = stackTrace;
  while (current != null && seen.add(current)) {
    if (current is DioException && stack == null) stack = current.stackTrace;
    if (current is DiagnosticError &&
        current.diagnosticContext['secret_context'] == true) {
      secretContext = true;
    }
    String message;
    try {
      if (secretContext &&
          current is! DiagnosticError &&
          current is! FormatException) {
        message = '[REDACTED_SECRET_CONTEXT]';
      } else if (current is DioException) {
        message = current.message ?? current.type.name;
      } else if (current is FormatException) {
        message = current.message;
      } else {
        message = current.toString();
      }
    } catch (_) {
      message = '异常对象无法生成描述';
    }
    chain.add({
      'type': current.runtimeType.toString(),
      'message': DiagnosticRedactor.text(message),
      if (current is FormatException) 'offset': current.offset,
      if (stack != null) 'stack_trace': stack.toString(),
      if (current is DiagnosticError)
        'context': DiagnosticRedactor.value(current.diagnosticContext),
    });
    if (current is DiagnosticError) {
      stack = current.causeStackTrace;
      current = current.cause;
    } else if (current is DioException) {
      stack = current.stackTrace;
      current = current.error;
    } else {
      current = null;
    }
  }
  if (current != null) chain.add({'message': '异常原因链包含循环引用'});
  return chain;
}

/// CAS 和旧 UI 调用的兼容门面，HTTP 行为统一委托给 CampusTransport。
class PortalHttp {
  PortalHttp(this.dio, {this.trust})
    : _transport = CampusTransport.fromDio(dio, trust: trust);
  final Dio dio;
  final AiaTrust? trust;
  final CampusTransport _transport;
  static const timeout = Duration(seconds: 30);
  static const maxRedirects = 10;
  static const redirectCodes = [301, 302, 303, 307, 308];
  static bool isRedirect(int? status) =>
      status != null && redirectCodes.contains(status);
  static bool isLoginResponse(Response<dynamic> response) =>
      isGlobalAuthExpired(response);

  static Options options({
    Map<String, String>? headers,
    String? contentType,
    ResponseType responseType = ResponseType.plain,
  }) => Options(
    headers: headers,
    contentType: contentType,
    responseType: responseType,
    followRedirects: false,
    validateStatus: (status) => status != null && status < 500,
    sendTimeout: timeout,
    receiveTimeout: timeout,
  );

  Future<Response<dynamic>> get(
    Uri uri, {
    Map<String, String>? headers,
    ResponseType responseType = ResponseType.plain,
    CancelToken? cancelToken,
  }) => _transport.get(
    uri,
    headers: headers,
    responseType: responseType,
    cancelToken: cancelToken,
    followRedirects: false,
  );

  Future<Response<dynamic>> post(
    Uri uri, {
    required Object data,
    Map<String, String>? headers,
    String? contentType,
    ResponseType responseType = ResponseType.plain,
    CancelToken? cancelToken,
  }) => _transport.post(
    uri,
    data: data,
    headers: headers,
    contentType: contentType,
    responseType: responseType,
    cancelToken: cancelToken,
    followRedirects: false,
    idempotent: false,
  );

  Future<Response<dynamic>> send(
    Future<Response<dynamic>> Function() request,
  ) => _transport.sendCallback(request);

  Future<Response<dynamic>> followRedirects(
    Response<dynamic> response, {
    CancelToken? cancelToken,
  }) => _transport.sendCallback(
    () => _transport.followRedirects(response, cancelToken: cancelToken),
  );
}
