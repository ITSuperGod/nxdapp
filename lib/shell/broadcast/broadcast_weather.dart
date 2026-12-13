import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/config/api_endpoints.dart';
import '../../core/logging/app_log.dart';
import 'broadcast_script.dart';

/// 天气获取失败；[message] 可直接展示给用户。
class BroadcastWeatherException implements Exception {
  const BroadcastWeatherException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 天气客户端。
///
/// 只向自己的代理发送城市名；代理再转发给天气源。不携带门户 Cookie、学号或
/// 设备信息，日志也不记录城市名。
class BroadcastWeatherClient {
  BroadcastWeatherClient({Dio? dio})
    : _ownsDio = dio == null,
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 12),
              sendTimeout: const Duration(seconds: 8),
            ),
          );

  static final _log = AppLog.logger('broadcast.weather');

  final Dio _dio;
  final bool _ownsDio;

  Future<BroadcastWeatherInfo> fetch(
    String city, {
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await _dio.get<Object?>(
        kWeatherEndpoint,
        queryParameters: {'city': city},
        options: Options(
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $kThirdPartyToken',
          },
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
        ),
        cancelToken: cancelToken,
      );
      final raw = response.data;
      final body = raw is String && raw.isNotEmpty ? jsonDecode(raw) : raw;
      if (body is! Map) throw const BroadcastWeatherException('天气服务返回格式不正确');
      final status = response.statusCode ?? 0;
      if (status < 200 || status >= 300) {
        final message = body['error'];
        throw BroadcastWeatherException(
          message is String && message.isNotEmpty ? message : '天气获取失败（$status）',
        );
      }
      final info = _fromJson(body);
      _log.debug('fetch_ok', fields: {'status': status});
      return info;
    } on BroadcastWeatherException {
      rethrow;
    } on DioException catch (error) {
      _log.debug('fetch_failed', fields: {'type': error.type.name});
      throw BroadcastWeatherException(switch (error.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout => '天气请求超时，请稍后重试',
        DioExceptionType.connectionError => '网络不可用，无法获取天气',
        _ => '天气获取失败，请稍后重试',
      });
    } on FormatException {
      _log.debug('fetch_failed', fields: {'type': 'format'});
      throw const BroadcastWeatherException('天气服务返回格式不正确');
    }
  }

  static BroadcastWeatherInfo _fromJson(Map<dynamic, dynamic> raw) {
    final city = '${raw['city'] ?? ''}'.trim();
    if (city.isEmpty) throw const BroadcastWeatherException('天气服务没有返回城市');
    final forecast = raw['forecast'];
    Map<dynamic, dynamic>? tomorrow;
    if (forecast is List) {
      final tomorrowKey = _dateKey(DateTime.now().add(const Duration(days: 1)));
      for (final day in forecast) {
        if (day is! Map) continue;
        if ('${day['date'] ?? ''}'.startsWith(tomorrowKey)) {
          tomorrow = day;
          break;
        }
      }
      if (tomorrow == null && forecast.length > 1) {
        final second = forecast[1];
        if (second is Map) tomorrow = second;
      }
    }
    return BroadcastWeatherInfo(
      city: city,
      description: '${raw['weather'] ?? ''}'.trim(),
      temperature: _num(raw['temperature']),
      tempMax: _num(raw['tempMax']),
      tempMin: _num(raw['tempMin']),
      humidity: _num(raw['humidity']),
      windDirection: '${raw['windDirection'] ?? ''}'.trim(),
      windPower: '${raw['windPower'] ?? ''}'.trim(),
      tomorrowDescription: '${tomorrow?['weatherDay'] ?? ''}'.trim(),
      tomorrowTempMax: _num(tomorrow?['tempMax']),
      tomorrowTempMin: _num(tomorrow?['tempMin']),
    );
  }

  static num? _num(Object? value) =>
      value is num && value.isFinite ? value : null;

  static String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  void close() {
    if (_ownsDio) _dio.close(force: true);
  }
}
