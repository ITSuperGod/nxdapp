import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/config/api_endpoints.dart';
import '../../core/logging/app_log.dart';

/// 在线音色合成失败；[message] 可直接展示给用户。
class BroadcastVoiceException implements Exception {
  const BroadcastVoiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 服务端提供的在线音色。
class BroadcastOnlineVoice {
  const BroadcastOnlineVoice({
    required this.id,
    required this.label,
    this.description = '',
  });

  final String id;
  final String label;
  final String description;

  static BroadcastOnlineVoice? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? ''}'.trim();
    if (id.isEmpty) return null;
    final label = '${raw['label'] ?? ''}'.trim();
    return BroadcastOnlineVoice(
      id: id,
      label: label.isEmpty ? id : label,
      description: '${raw['description'] ?? ''}'.trim(),
    );
  }

  /// 解析 `{"voices": [...]}`；字段缺失或不是列表时返回空列表。
  static List<BroadcastOnlineVoice> parseList(Object? raw) {
    if (raw is! Map) return const <BroadcastOnlineVoice>[];
    final list = raw['voices'];
    if (list is! List) return const <BroadcastOnlineVoice>[];
    final voices = <BroadcastOnlineVoice>[];
    for (final item in list) {
      final voice = fromJson(item);
      if (voice != null) voices.add(voice);
    }
    return List.unmodifiable(voices);
  }
}

/// 在线音色客户端。
///
/// 只发送播报文稿、音色 id 和语速，返回 mp3 字节；不携带门户凭据、Cookie 或学号。
class BroadcastVoiceClient {
  BroadcastVoiceClient({Dio? dio})
    : _ownsDio = dio == null,
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 60),
              sendTimeout: const Duration(seconds: 8),
            ),
          );

  /// 设置页与播报共用同一个客户端，避免重复建连接池。
  static final instance = BroadcastVoiceClient();

  static final _log = AppLog.logger('broadcast.voice');

  final Dio _dio;
  final bool _ownsDio;

  Map<String, String> get _headers => {
    'Accept': 'application/json',
    'Authorization': 'Bearer $kThirdPartyToken',
  };

  Future<List<BroadcastOnlineVoice>> fetchVoices() async {
    try {
      final response = await _dio.get<Object?>(
        kTtsEndpoint,
        queryParameters: const {'voices': 1},
        options: Options(
          headers: _headers,
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
        ),
      );
      final body = _decode(response.data);
      final status = response.statusCode ?? 0;
      if (status < 200 || status >= 300) {
        throw BroadcastVoiceException(_errorMessage(body, status));
      }
      final voices = BroadcastOnlineVoice.parseList(body);
      if (voices.isEmpty) throw const BroadcastVoiceException('音色服务没有返回可用音色');
      return voices;
    } on BroadcastVoiceException {
      rethrow;
    } on DioException catch (error) {
      _log.debug('voices_failed', fields: {'type': error.type.name});
      throw BroadcastVoiceException(_networkMessage(error));
    } on FormatException {
      throw const BroadcastVoiceException('音色服务返回格式不正确');
    }
  }

  Future<Uint8List> synthesize({
    required String text,
    required String voice,
    required double rate,
  }) async {
    try {
      final response = await _dio.post<List<int>>(
        kTtsEndpoint,
        data: jsonEncode({'text': text, 'voice': voice, 'rate': rate}),
        options: Options(
          headers: {..._headers, 'Content-Type': 'application/json'},
          responseType: ResponseType.bytes,
          validateStatus: (_) => true,
        ),
      );
      final status = response.statusCode ?? 0;
      final bytes = response.data;
      if (status == 200 && bytes != null && bytes.isNotEmpty) {
        _log.debug(
          'synth_ok',
          fields: {'status': status, 'bytes': bytes.length},
        );
        return Uint8List.fromList(bytes);
      }
      final body = bytes == null || bytes.isEmpty
          ? null
          : _decode(utf8.decode(bytes, allowMalformed: true));
      throw BroadcastVoiceException(_errorMessage(body, status));
    } on BroadcastVoiceException {
      rethrow;
    } on DioException catch (error) {
      _log.debug('synth_failed', fields: {'type': error.type.name});
      throw BroadcastVoiceException(_networkMessage(error));
    } on FormatException {
      throw const BroadcastVoiceException('音色服务返回格式不正确');
    }
  }

  static Object? _decode(Object? raw) {
    if (raw is String) return raw.isEmpty ? null : jsonDecode(raw);
    return raw;
  }

  static String _errorMessage(Object? body, int status) {
    if (body is Map) {
      final message = body['error'];
      if (message is String && message.isNotEmpty) return message;
    }
    return '在线音色合成失败（$status）';
  }

  static String _networkMessage(DioException error) => switch (error.type) {
    DioExceptionType.connectionTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.receiveTimeout => '在线音色合成超时，请稍后重试',
    DioExceptionType.connectionError => '网络不可用，无法使用在线音色',
    _ => '在线音色合成失败，请稍后重试',
  };

  void close() {
    if (_ownsDio) _dio.close(force: true);
  }
}

/// 播放合成好的语音；和音乐播放分开，避免抢同一个播放器。
class BroadcastSpeechPlayer {
  BroadcastSpeechPlayer._();

  static final instance = BroadcastSpeechPlayer._();
  static final _log = AppLog.logger('broadcast.voice');

  AudioPlayer? _player;
  bool _stopped = false;

  /// 上一次 [play] 是否被 [stop] 打断；用于区分「播完」和「用户停止」。
  bool get stopped => _stopped;

  /// 播放一段 mp3，直到播完或被 [stop] 打断。
  Future<void> play(Uint8List bytes) async {
    final player = _player ??= AudioPlayer();
    _stopped = false;
    final directory = await getTemporaryDirectory();
    final file = File(
      '${directory.path}${Platform.pathSeparator}xingli-speech.mp3',
    );
    await file.writeAsBytes(bytes, flush: true);
    await player.setFilePath(file.path);
    await player.play();
  }

  Future<void> stop() async {
    _stopped = true;
    try {
      await _player?.stop();
    } catch (error) {
      _log.debug('stop_failed', fields: {'type': error.runtimeType.toString()});
    }
  }

  Future<void> dispose() async {
    await _player?.dispose();
    _player = null;
  }
}
