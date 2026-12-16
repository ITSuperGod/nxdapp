import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/config/api_endpoints.dart';
import '../../core/logging/app_log.dart';
import 'canteen_models.dart';

/// 食堂接口失败；[message] 可直接展示给用户。
class CanteenException implements Exception {
  /// 创建接口异常，[statusCode] 为 HTTP 状态码（网络错误时为 `null`）。
  const CanteenException(this.message, {this.statusCode});

  /// 中文错误提示。
  final String message;

  /// HTTP 状态码；网络失败或解析失败时为 `null`。
  final int? statusCode;

  @override
  String toString() => message;
}

/// 把服务端返回的相对图片路径拼成可访问的完整地址。
String canteenAssetUrl(String path, {String baseUrl = kCanteenEndpoint}) {
  final trimmed = path.trim();
  if (trimmed.isEmpty) return '';
  final uri = Uri.tryParse(trimmed);
  if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
    return trimmed;
  }
  final base = baseUrl.endsWith('/') ? baseUrl : '$baseUrl/';
  final relative = trimmed.startsWith('/') ? trimmed.substring(1) : trimmed;
  return '$base$relative';
}

/// 食堂公开接口的抽象，便于控制器测试替换。
abstract interface class CanteenGateway {
  /// 获取地点目录与上传限制。
  Future<CanteenMeta> fetchMeta();

  /// 获取已通过审核的食堂列表。
  Future<CanteenListResult> fetchList({
    String query = '',
    String area = '',
    String spot = '',
    CanteenSort sort = CanteenSort.defaultOrder,
  });

  /// 提交匿名评分；修改评分时用 [previous] 传入本机上次评分。
  Future<CanteenRatingResult> rate({
    required int id,
    required int score,
    int? previous,
  });

  /// 发布匿名评论。
  Future<CanteenCommentResult> addComment({
    required int id,
    required String text,
  });

  /// 匿名提交新食堂，等待后台审核。
  Future<CanteenReceipt> submit({
    required String name,
    required String area,
    required String spot,
    required String description,
    required List<CanteenUploadFile> photos,
    CanteenUploadFile? qr,
  });

  /// 释放底层 HTTP 客户端。
  void close();
}

/// 「吃什么」食堂公开 API 客户端。
///
/// 使用独立 Dio，不携带门户 Cookie、学号或设备信息，只附带第三方服务要求的
/// Bearer 令牌；不记录搜索词、提交内容或评论正文。
class CanteenApi implements CanteenGateway {
  /// 创建客户端；测试可注入自定义 [dio] 与 [endpoint]。
  CanteenApi({Dio? dio, String? endpoint})
    : _ownsDio = dio == null,
      _endpoint = endpoint ?? kCanteenApiEndpoint,
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 60),
              sendTimeout: const Duration(seconds: 60),
            ),
          );

  static final _log = AppLog.logger('canteen.api');

  final Dio _dio;
  final bool _ownsDio;
  final String _endpoint;

  @override
  Future<CanteenMeta> fetchMeta() async {
    final body = await _request('meta');
    return _parse(() => CanteenMeta.fromJson(body));
  }

  @override
  Future<CanteenListResult> fetchList({
    String query = '',
    String area = '',
    String spot = '',
    CanteenSort sort = CanteenSort.defaultOrder,
  }) async {
    final trimmedArea = area.trim();
    final params = <String, dynamic>{
      if (query.trim().isNotEmpty) 'q': query.trim(),
      if (trimmedArea.isNotEmpty) 'area': trimmedArea,
      if (trimmedArea.isNotEmpty && spot.trim().isNotEmpty) 'spot': spot.trim(),
      'sort': sort.value,
    };
    final body = await _request('list', query: params);
    return _parse(() => CanteenListResult.fromJson(body));
  }

  @override
  Future<CanteenRatingResult> rate({
    required int id,
    required int score,
    int? previous,
  }) async {
    final body = await _request(
      'rate',
      jsonBody: {'id': id, 'score': score, 'previous': ?previous},
    );
    return _parse(() => CanteenRatingResult.fromJson(body));
  }

  @override
  Future<CanteenCommentResult> addComment({
    required int id,
    required String text,
  }) async {
    final body = await _request('comment', jsonBody: {'id': id, 'text': text});
    return _parse(() => CanteenCommentResult.fromJson(body));
  }

  @override
  Future<CanteenReceipt> submit({
    required String name,
    required String area,
    required String spot,
    required String description,
    required List<CanteenUploadFile> photos,
    CanteenUploadFile? qr,
  }) async {
    final form = FormData();
    form.fields
      ..add(MapEntry('name', name))
      ..add(MapEntry('area', area))
      ..add(MapEntry('spot', spot))
      ..add(MapEntry('description', description))
      // 蜜罐字段始终留空，避免被自动脚本误提交。
      ..add(MapEntry('website', ''));
    for (final photo in photos) {
      form.files.add(
        MapEntry(
          'photos[]',
          MultipartFile.fromBytes(
            photo.bytes,
            filename: photo.name,
            contentType: DioMediaType.parse(photo.mimeType),
          ),
        ),
      );
    }
    if (qr != null) {
      form.files.add(
        MapEntry(
          'qr',
          MultipartFile.fromBytes(
            qr.bytes,
            filename: qr.name,
            contentType: DioMediaType.parse(qr.mimeType),
          ),
        ),
      );
    }
    final body = await _request('submit', formData: form);
    return _parse(() => CanteenReceipt.fromJson(body));
  }

  @override
  void close() {
    if (_ownsDio) _dio.close(force: true);
  }

  Future<Map<String, dynamic>> _request(
    String action, {
    Map<String, dynamic>? query,
    Object? jsonBody,
    FormData? formData,
  }) => _log.inSpan(() async {
    final isGet = jsonBody == null && formData == null;
    try {
      final response = await _dio.request<Object?>(
        _endpoint,
        data: formData ?? jsonBody,
        queryParameters: {'action': action, ...?query},
        options: Options(
          method: isGet ? 'GET' : 'POST',
          headers: {
            'Authorization': 'Bearer $kThirdPartyToken',
            if (jsonBody != null)
              'Content-Type': 'application/json; charset=utf-8',
          },
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
        ),
      );
      final status = response.statusCode ?? 0;
      final body = _decodeBody(response.data);
      _log.debug('response', fields: {'action': action, 'status': status});
      if (status < 200 || status >= 300) {
        throw CanteenException(_errorMessage(body, status), statusCode: status);
      }
      if (body == null) {
        throw CanteenException('服务器返回格式不正确', statusCode: status);
      }
      return body;
    } on CanteenException {
      rethrow;
    } on FormatException catch (error, stackTrace) {
      _log.warning(
        'decode.failed',
        fields: {'action': action},
        error: error,
        stackTrace: stackTrace,
        errorKind: AppLog.errorKindFor(error),
      );
      throw const CanteenException('服务器返回格式不正确');
    } on DioException catch (error, stackTrace) {
      _log.warning(
        'request.failed',
        fields: {'action': action, 'error_type': error.type.name},
        error: error,
        stackTrace: stackTrace,
        errorKind: AppLog.errorKindFor(error),
      );
      throw CanteenException(_networkMessage(error));
    }
  });

  static Map<String, dynamic>? _decodeBody(Object? raw) {
    if (raw == null) return null;
    if (raw is Map) return canteenJsonMap(raw);
    if (raw is String) {
      final text = raw.trim();
      if (text.isEmpty) return null;
      return canteenJsonMap(jsonDecode(text));
    }
    return null;
  }

  static String _errorMessage(Map<String, dynamic>? body, int status) {
    if (status == 413) return '上传内容过大，请减少照片或压缩后重试';
    final error = body?['error'];
    if (error is String && error.trim().isNotEmpty) return error.trim();
    return '请求失败（$status）';
  }

  static String _networkMessage(DioException error) {
    if (error.error is FormatException) return '服务器返回格式不正确';
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => '请求超时，请稍后重试',
      DioExceptionType.connectionError => '网络不可用，请检查网络后重试',
      _ => '请求失败，请稍后重试',
    };
  }

  static T _parse<T>(T Function() parser) {
    try {
      return parser();
    } on FormatException {
      throw const CanteenException('服务器返回格式不正确');
    } on TypeError {
      throw const CanteenException('服务器返回格式不正确');
    }
  }
}
