import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/config/api_endpoints.dart';
import '../../core/logging/app_log.dart';
import 'broadcast_script.dart';
import 'broadcast_settings.dart';

/// 音乐解析失败；[message] 可直接展示给用户。
class BroadcastMusicException implements Exception {
  const BroadcastMusicException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 一首已解析出直链的曲目。
class BroadcastTrack {
  const BroadcastTrack({
    required this.title,
    required this.url,
    this.artist = '',
    this.album = '',
    this.cover = '',
    this.duration = 0,
    this.source = '',
  });

  final String title;
  final String artist;
  final String album;
  final String cover;
  final int duration;
  final String url;
  final String source;

  /// 「歌手 · 歌名」；歌手为空时只有歌名。
  String get label =>
      artist.trim().isEmpty ? title : '${artist.trim()} · $title';

  static BroadcastTrack fromJson(Map<dynamic, dynamic> raw) {
    final url = '${raw['url'] ?? ''}'.trim();
    if (!url.startsWith('https://') && !url.startsWith('http://')) {
      throw const BroadcastMusicException('音乐服务没有返回播放地址');
    }
    return BroadcastTrack(
      title: '${raw['title'] ?? ''}'.trim().isEmpty
          ? '未知曲目'
          : '${raw['title']}'.trim(),
      artist: '${raw['artist'] ?? ''}'.trim(),
      album: '${raw['album'] ?? ''}'.trim(),
      cover: '${raw['cover'] ?? ''}'.trim(),
      duration: raw['duration'] is num ? (raw['duration'] as num).toInt() : 0,
      url: url,
      source: '${raw['source'] ?? ''}'.trim(),
    );
  }
}

/// 音乐直链解析客户端。
///
/// 只发送歌名或歌手名，由服务端解析出可免费播放的曲目直链；客户端不缓存直链
/// 到磁盘，且每次播放前重新解析，因为上游直链有时效。
class BroadcastMusicClient {
  BroadcastMusicClient({Dio? dio})
    : _ownsDio = dio == null,
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 15),
              sendTimeout: const Duration(seconds: 8),
            ),
          );

  static final _log = AppLog.logger('broadcast.music');

  final Dio _dio;
  final bool _ownsDio;

  Future<BroadcastTrack> resolve(String query) async {
    try {
      final response = await _dio.get<Object?>(
        kMusicEndpoint,
        queryParameters: {'q': query},
        options: Options(
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer $kThirdPartyToken',
          },
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
        ),
      );
      final raw = response.data;
      final body = raw is String && raw.isNotEmpty ? jsonDecode(raw) : raw;
      if (body is! Map) throw const BroadcastMusicException('音乐服务返回格式不正确');
      final status = response.statusCode ?? 0;
      if (status < 200 || status >= 300) {
        final message = body['error'];
        throw BroadcastMusicException(
          message is String && message.isNotEmpty ? message : '音乐解析失败（$status）',
        );
      }
      final track = BroadcastTrack.fromJson(body);
      _log.debug('resolve_ok', fields: {'status': status});
      return track;
    } on BroadcastMusicException {
      rethrow;
    } on DioException catch (error) {
      _log.debug('resolve_failed', fields: {'type': error.type.name});
      throw BroadcastMusicException(switch (error.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout => '音乐请求超时，请稍后重试',
        DioExceptionType.connectionError => '网络不可用，无法获取音乐',
        _ => '音乐解析失败，请稍后重试',
      });
    } on FormatException {
      _log.debug('resolve_failed', fields: {'type': 'format'});
      throw const BroadcastMusicException('音乐服务返回格式不正确');
    }
  }

  void close() {
    if (_ownsDio) _dio.close(force: true);
  }
}

/// 播放状态。
enum BroadcastMusicPhase { idle, preparing, playing, paused }

/// 「今日推荐音乐」的解析与播放。
///
/// 播放器只在真正开始播放时创建，未播放时不占用音频通道，也让没有播放能力的
/// 环境（例如 widget 测试）不受影响。
class BroadcastMusicController extends ChangeNotifier {
  BroadcastMusicController._();

  static final instance = BroadcastMusicController._();
  static final _log = AppLog.logger('broadcast.music');

  final BroadcastMusicClient _client = BroadcastMusicClient();

  BroadcastMusicPhase _phase = BroadcastMusicPhase.idle;
  BroadcastTrack? _track;
  DateTime? _resolvedAt;
  String _query = '';
  String? _message;
  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _stateSubscription;
  final MusicQueryRotation _rotation = MusicQueryRotation();

  BroadcastMusicPhase get phase => _phase;
  BroadcastTrack? get track => _track;

  /// 上一次失败的原因；成功解析或开始播放后清空。
  String? get message => _message;

  /// 今天默认推荐的查询词；设置还没读出来时用默认曲目池。
  String get todayQuery => dailyMusicQuery(
    BroadcastSettingsController.instance.value,
    DateTime.now(),
  );

  Stream<Duration> get positionStream =>
      _player?.positionStream ?? const Stream<Duration>.empty();

  Duration? get duration => _player?.duration;

  bool get active =>
      _phase == BroadcastMusicPhase.playing ||
      _phase == BroadcastMusicPhase.paused;

  /// 解析今天的推荐曲目；[force] 为真时忽略缓存重新解析。
  ///
  /// 返回 null 表示拿不到可播放的版本，原因见 [message]。
  Future<BroadcastTrack?> resolve(String query, {bool force = false}) async {
    final cached = _track;
    final resolvedAt = _resolvedAt;
    if (!force &&
        cached != null &&
        _query == query &&
        resolvedAt != null &&
        DateTime.now().difference(resolvedAt) < const Duration(minutes: 6)) {
      return cached;
    }
    try {
      final track = await _client.resolve(query);
      _query = query;
      _track = track;
      _resolvedAt = DateTime.now();
      _message = null;
      notifyListeners();
      return track;
    } on BroadcastMusicException catch (error) {
      _message = error.message;
      _log.debug('resolve_skipped', fields: {'reason': error.message});
      notifyListeners();
      return null;
    }
  }

  /// 开始播放今天的推荐；[query] 为空时用今天的默认推荐。
  Future<void> play({String? query}) async {
    if (_phase == BroadcastMusicPhase.preparing) return;
    final target = (query ?? (_track == null ? todayQuery : _query)).trim();
    if (target.isEmpty) return;
    _phase = BroadcastMusicPhase.preparing;
    notifyListeners();
    try {
      // 直链有时效：超过缓存窗口就重新解析，避免播到一半 404。
      final track = await resolve(target);
      if (track == null) {
        _phase = BroadcastMusicPhase.idle;
        notifyListeners();
        return;
      }
      final player = _player ?? _createPlayer();
      await player.setUrl(track.url);
      _message = null;
      _phase = BroadcastMusicPhase.playing;
      notifyListeners();
      unawaited(
        player.play().catchError((Object error) {
          _log.debug(
            'play_failed',
            fields: {'type': error.runtimeType.toString()},
          );
          _message = '播放失败，请稍后重试';
          _phase = BroadcastMusicPhase.idle;
          notifyListeners();
        }),
      );
    } catch (error) {
      _log.debug('play_failed', fields: {'type': error.runtimeType.toString()});
      _message = '播放失败，请稍后重试';
      _phase = BroadcastMusicPhase.idle;
      notifyListeners();
    }
  }

  /// 暂停或继续。
  Future<void> toggle() async {
    final player = _player;
    if (player == null) {
      await play();
      return;
    }
    if (_phase == BroadcastMusicPhase.playing) {
      await player.pause();
      _phase = BroadcastMusicPhase.paused;
      notifyListeners();
      return;
    }
    if (_phase == BroadcastMusicPhase.paused) {
      _phase = BroadcastMusicPhase.playing;
      notifyListeners();
      unawaited(player.play().catchError((Object _) {}));
      return;
    }
    await play();
  }

  /// 停止并回到空闲；保留已解析的曲目信息，方便再次播放。
  Future<void> stop() async {
    final player = _player;
    _phase = BroadcastMusicPhase.idle;
    notifyListeners();
    await player?.stop();
  }

  /// 下一首：按偏好随机挑一个查询词，不会立刻重复当前这首。
  ///
  /// 一个查询词解析不到可播放版本时会停在那里（[message] 给出原因），
  /// 不会自动连环重试，避免把限流打满。
  Future<void> next() async {
    final pool = musicQueryPool(BroadcastSettingsController.instance.value);
    final picked = _rotation.next(pool: pool, avoid: _query);
    if (picked == null) return;
    await play(query: picked);
  }

  AudioPlayer _createPlayer() {
    final player = AudioPlayer();
    _player = player;
    _stateSubscription = player.playerStateStream.listen((state) {
      if (state.processingState != ProcessingState.completed) return;
      if (_phase != BroadcastMusicPhase.playing) return;
      // 一首放完接着放下一首，像电台一样连续；按停止就不再续播。
      _phase = BroadcastMusicPhase.idle;
      notifyListeners();
      unawaited(next());
    });
    return player;
  }

  @override
  void dispose() {
    _stateSubscription?.cancel();
    unawaited(_player?.dispose());
    super.dispose();
  }
}
