import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/config/api_endpoints.dart';
import 'calendar_models.dart';

/// AI 解析出的一条日程草稿；时间保留原始 ISO 字符串，方便用户直接修改。
class CalendarAiDraft {
  const CalendarAiDraft({
    required this.title,
    required this.start,
    required this.end,
    required this.allDay,
    required this.confidence,
    this.location = '',
    this.reminder = '',
  });

  final String title;
  final String start;
  final String end;
  final bool allDay;
  final String location;

  /// 提前提醒分钟，保留字符串；留空表示不提醒。
  final String reminder;
  final double confidence;

  CalendarAiDraft copyWith({
    String? title,
    String? start,
    String? end,
    bool? allDay,
    String? location,
    String? reminder,
  }) => CalendarAiDraft(
    title: title ?? this.title,
    start: start ?? this.start,
    end: end ?? this.end,
    allDay: allDay ?? this.allDay,
    location: location ?? this.location,
    reminder: reminder ?? this.reminder,
    confidence: confidence,
  );
}

/// AI 解析失败；message 可直接展示给用户。
class CalendarAiException implements Exception {
  const CalendarAiException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 日程 AI 解析客户端。
///
/// 只发送用户输入、当前时间与最近 10 条日程的标题/起止时间；使用独立的 Dio，
/// 不携带门户 Cookie、学号或设备信息。
class CalendarAiClient {
  CalendarAiClient({Dio? dio})
    : _ownsDio = dio == null,
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 40),
              sendTimeout: const Duration(seconds: 20),
            ),
          );

  final Dio _dio;
  final bool _ownsDio;

  Future<List<CalendarAiDraft>> parse(
    String text, {
    List<CalendarEvent> recent = const [],
    CancelToken? cancelToken,
  }) async {
    final now = DateTime.now();
    try {
      final response = await _dio.post<Object?>(
        kCalendarAiEndpoint,
        data: {
          'text': text,
          'now': _isoWithOffset(now),
          'timeZone': now.timeZoneName,
          'recentEvents': [
            for (final event in recent.take(10))
              {
                'title': event.title,
                'start': event.start.toIso8601String(),
                'end': event.end.toIso8601String(),
              },
          ],
        },
        options: Options(
          headers: {
            'Content-Type': 'application/json; charset=utf-8',
            'Authorization': 'Bearer $kCalendarAiToken',
          },
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
        ),
        cancelToken: cancelToken,
      );
      final raw = response.data;
      final body = raw is String && raw.isNotEmpty
          ? jsonDecode(raw)
          : const <String, dynamic>{};
      if (body is! Map) throw const CalendarAiException('服务器返回格式不正确');
      final status = response.statusCode ?? 0;
      if (status < 200 || status >= 300) {
        final message = body['error'];
        throw CalendarAiException(
          message is String && message.isNotEmpty ? message : '请求失败（$status）',
        );
      }
      final events = body['events'];
      if (events is! List) throw const CalendarAiException('服务器未返回日程');
      if (events.length > 20) throw const CalendarAiException('解析日程数量过多');
      return [
        for (final item in events)
          if (item is Map) _draftFromJson(item),
      ];
    } on CalendarAiException {
      rethrow;
    } on DioException catch (error) {
      throw CalendarAiException(switch (error.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout => '请求超时，请稍后重试',
        DioExceptionType.connectionError => '网络不可用，请检查网络后重试',
        _ => '请求失败，请稍后重试',
      });
    } on FormatException {
      throw const CalendarAiException('服务器返回格式不正确');
    }
  }

  static CalendarAiDraft _draftFromJson(Map<dynamic, dynamic> raw) {
    final start = raw['start'];
    final title = raw['title'];
    if (title is! String || title.trim().isEmpty) {
      throw const CalendarAiException('服务器返回的日程缺少标题');
    }
    final startTime = DateTime.tryParse('$start');
    if (startTime == null) {
      throw const CalendarAiException('服务器返回的开始时间无效');
    }
    final allDay = raw['allDay'] == true;
    final endRaw = raw['end'];
    final endTime = endRaw is String
        ? DateTime.tryParse(endRaw)
        : allDay
        ? DateTime(startTime.year, startTime.month, startTime.day + 1)
        : startTime.add(const Duration(hours: 1));
    if (endTime == null || !endTime.isAfter(startTime)) {
      throw const CalendarAiException('服务器返回的结束时间必须晚于开始时间');
    }
    final confidence = raw['confidence'];
    if (confidence is! num ||
        !confidence.isFinite ||
        confidence < 0 ||
        confidence > 1) {
      throw const CalendarAiException('服务器返回的置信度无效');
    }
    return CalendarAiDraft(
      title: title.trim(),
      start: startTime.toIso8601String(),
      end: endTime.toIso8601String(),
      allDay: allDay,
      location: '${raw['location'] ?? ''}'.trim(),
      reminder: raw['reminderMinutes'] is num
          ? '${(raw['reminderMinutes'] as num).toInt()}'
          : '',
      confidence: confidence.toDouble(),
    );
  }

  /// 带时区偏移的 ISO8601，供服务端理解「现在」。
  static String _isoWithOffset(DateTime value) {
    final offset = value.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final absolute = offset.abs();
    final hours = absolute.inHours.toString().padLeft(2, '0');
    final minutes = (absolute.inMinutes % 60).toString().padLeft(2, '0');
    final local = value.toIso8601String();
    return '$local$sign$hours:$minutes';
  }

  void close() {
    if (_ownsDio) _dio.close(force: true);
  }
}
