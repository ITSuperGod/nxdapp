import 'package:dio/dio.dart';

import '../config/api_endpoints.dart';
import '../logging/http_diagnostics.dart';

final _ownedOrigin = Uri.parse(kApiBase);

/// 判断初始请求是否指向自有服务的 HTTPS 原点。
bool isOwnedApiUri(Uri uri) =>
    uri.scheme == 'https' &&
    uri.host == _ownedOrigin.host &&
    uri.port == _ownedOrigin.port &&
    uri.userInfo.isEmpty;

/// 创建自有服务专用客户端，不复用门户会话，也不附加任何客户端或设备信息。
///
/// 调用者负责关闭所创建的客户端。初始请求只允许访问自有服务，重定向遵循 Dio
/// 默认行为及调用方配置。
Dio createOwnedApiDio({BaseOptions? options}) {
  final dio = Dio(
    options ??
        BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
  );
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (request, handler) {
        if (!isOwnedApiUri(request.uri)) {
          handler.reject(
            DioException(
              requestOptions: request,
              type: DioExceptionType.unknown,
              error: StateError('自有服务客户端不允许访问此地址'),
            ),
          );
          return;
        }
        handler.next(request);
      },
    ),
  );
  installHttpDiagnostics(dio);
  return dio;
}
