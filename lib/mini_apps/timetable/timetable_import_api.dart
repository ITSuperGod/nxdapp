import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/config/api_endpoints.dart';
import 'timetable_import_models.dart';

/// 通过第三方 WakeUp 分享解析服务把 32 位口令换回课表原文。
///
/// 使用独立的 Dio，不携带门户 Cookie、学号或设备信息。
class TimetableImportApi {
  TimetableImportApi({Dio? dio})
    : _ownsDio = dio == null,
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              sendTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 50),
            ),
          );

  final Dio _dio;
  final bool _ownsDio;

  /// 根据粘贴文本提取口令并拉取解析后的课表结构。
  Future<WakeupImportResult> fetchByShareText(
    String rawInput, {
    CancelToken? cancelToken,
  }) async {
    final shareKey = extractWakeupShareKey(rawInput);
    try {
      final response = await _dio.post<Object?>(
        kWakeupImportEndpoint,
        data: {'code': shareKey},
        options: Options(
          headers: {
            'Content-Type': 'application/json; charset=utf-8',
            'Authorization': 'Bearer $kThirdPartyToken',
          },
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
        ),
        cancelToken: cancelToken,
      );
      final raw = response.data;
      final body = raw is String && raw.isNotEmpty
          ? jsonDecode(raw)
          : raw is Map
          ? Map<String, dynamic>.from(raw)
          : const <String, dynamic>{};
      if (body is! Map) {
        throw const TimetableImportException(
          '解析口令失败，服务器返回了无效数据',
          code: 'import_invalid_response',
        );
      }
      final status = response.statusCode ?? 0;
      final shareData = body['shareData'];
      if (status < 200 || status >= 300 || shareData is! String) {
        final message = body['error'];
        throw TimetableImportException(
          message is String && message.isNotEmpty
              ? message
              : status == 404
              ? '课表解析服务暂不可用，请稍后重试'
              : '无法解析口令，请检查网络或稍后重试',
          code: 'import_request_failed',
        );
      }
      return WakeupImportParser.parsePayload(Map<String, dynamic>.from(body));
    } on TimetableImportException {
      rethrow;
    } on DioException catch (error, stackTrace) {
      if (CancelToken.isCancel(error)) rethrow;
      throw TimetableImportException(
        switch (error.type) {
          DioExceptionType.connectionTimeout ||
          DioExceptionType.sendTimeout ||
          DioExceptionType.receiveTimeout => '请求超时，请稍后重试',
          DioExceptionType.connectionError => '网络不可用，请检查网络后重试',
          _ => '无法解析口令，请检查网络或稍后重试',
        },
        code: 'import_request_failed',
        cause: error,
        causeStackTrace: stackTrace,
      );
    } on FormatException catch (error, stackTrace) {
      throw TimetableImportException(
        '解析口令失败，服务器返回了无效数据',
        code: 'import_invalid_response',
        cause: error,
        causeStackTrace: stackTrace,
      );
    }
  }

  /// 释放本类创建的网络客户端。
  void close() {
    if (_ownsDio) _dio.close(force: true);
  }
}
