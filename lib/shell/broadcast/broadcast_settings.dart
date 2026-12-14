import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/app_directories.dart';
import '../../core/logging/app_log.dart';

/// 一个可选音色。
///
/// [id] 与设置里的 [BroadcastSettings.voiceId] 对应：系统音色是 `female_default`，
/// 其余是在线音色的 edge-tts 名称（形如 `zh-CN-XiaoxiaoNeural`）。
class BroadcastVoice {
  const BroadcastVoice({
    required this.id,
    required this.label,
    required this.description,
  });

  final String id;
  final String label;
  final String description;

  static const defaultFemale = BroadcastVoice(
    id: 'female_default',
    label: '默认女声',
    description: '系统自带，离线可用',
  );

  static const builtIn = <BroadcastVoice>[defaultFemale];

  /// [id] 是否指向服务端在线音色；空值和系统音色都返回 false。
  static bool isOnlineId(String id) => id.isNotEmpty && id != defaultFemale.id;
}

/// 今日播报的本地偏好；全部不敏感，存在应用支持目录的 `settings/broadcast.json`。
class BroadcastSettings {
  const BroadcastSettings({
    this.weatherEnabled = true,
    this.coursesEnabled = true,
    this.todosEnabled = true,
    this.musicEnabled = true,
    this.coupleEnabled = false,
    this.city = '南京',
    this.speechRate = 1.0,
    this.voiceId = 'female_default',
    this.voiceName = '默认女声',
    this.favoriteArtists = const <String>[],
    this.favoriteSongs = const <String>[],
  });

  final bool weatherEnabled;
  final bool coursesEnabled;
  final bool todosEnabled;
  final bool musicEnabled;

  /// 是否在课程段后补一句 TA 今天的课（仅情侣课表已连接时可选）。
  final bool coupleEnabled;

  /// 天气查询使用的城市名，直接交给服务端。
  final String city;

  /// 语速倍率，0.5–2.0；1.0 为系统默认。
  final double speechRate;

  final String voiceId;
  final String voiceName;

  /// 喜欢的歌手 / 歌曲，用于挑选「今日推荐音乐」。
  final List<String> favoriteArtists;
  final List<String> favoriteSongs;

  bool get hasAnyContent =>
      weatherEnabled || coursesEnabled || todosEnabled || musicEnabled;

  BroadcastSettings copyWith({
    bool? weatherEnabled,
    bool? coursesEnabled,
    bool? todosEnabled,
    bool? musicEnabled,
    bool? coupleEnabled,
    String? city,
    double? speechRate,
    String? voiceId,
    String? voiceName,
    List<String>? favoriteArtists,
    List<String>? favoriteSongs,
  }) => BroadcastSettings(
    weatherEnabled: weatherEnabled ?? this.weatherEnabled,
    coursesEnabled: coursesEnabled ?? this.coursesEnabled,
    todosEnabled: todosEnabled ?? this.todosEnabled,
    musicEnabled: musicEnabled ?? this.musicEnabled,
    coupleEnabled: coupleEnabled ?? this.coupleEnabled,
    city: city ?? this.city,
    speechRate: speechRate ?? this.speechRate,
    voiceId: voiceId ?? this.voiceId,
    voiceName: voiceName ?? this.voiceName,
    favoriteArtists: favoriteArtists ?? this.favoriteArtists,
    favoriteSongs: favoriteSongs ?? this.favoriteSongs,
  );

  Map<String, dynamic> toJson() => {
    'weatherEnabled': weatherEnabled,
    'coursesEnabled': coursesEnabled,
    'todosEnabled': todosEnabled,
    'musicEnabled': musicEnabled,
    'coupleEnabled': coupleEnabled,
    'city': city,
    'speechRate': speechRate,
    'voiceId': voiceId,
    'voiceName': voiceName,
    'favoriteArtists': favoriteArtists,
    'favoriteSongs': favoriteSongs,
  };

  static BroadcastSettings fromJson(Object? raw) {
    if (raw is! Map) return const BroadcastSettings();
    final city = '${raw['city'] ?? ''}'.trim();
    final rate = raw['speechRate'];
    final defaults = const BroadcastSettings();
    return BroadcastSettings(
      weatherEnabled: raw['weatherEnabled'] != false,
      coursesEnabled: raw['coursesEnabled'] != false,
      todosEnabled: raw['todosEnabled'] != false,
      musicEnabled: raw['musicEnabled'] != false,
      coupleEnabled: raw['coupleEnabled'] == true,
      city: city.isEmpty ? defaults.city : city,
      speechRate: rate is num && rate.isFinite
          ? rate.toDouble().clamp(0.5, 2.0)
          : defaults.speechRate,
      voiceId: '${raw['voiceId'] ?? defaults.voiceId}',
      voiceName: '${raw['voiceName'] ?? defaults.voiceName}',
      favoriteArtists: _stringList(raw['favoriteArtists']),
      favoriteSongs: _stringList(raw['favoriteSongs']),
    );
  }

  static List<String> _stringList(Object? raw) {
    if (raw is! List) return const <String>[];
    final seen = <String>{};
    final result = <String>[];
    for (final item in raw) {
      if (item is! String) continue;
      final text = item.trim();
      if (text.isEmpty || text.length > 40 || !seen.add(text)) continue;
      result.add(text);
      if (result.length >= 50) break;
    }
    return List.unmodifiable(result);
  }
}

/// 播报设置的全局单例：先读本地文件，设置页与播报按钮共用同一份值。
class BroadcastSettingsController extends ValueNotifier<BroadcastSettings> {
  BroadcastSettingsController._() : super(const BroadcastSettings());

  static final instance = BroadcastSettingsController._();
  static final _log = AppLog.logger('broadcast.settings');

  static const _fileName = 'broadcast.json';

  Future<void>? _loading;

  /// 冷启动读一次；读不到或文件损坏时保持默认值。
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final file = await _file();
    if (file == null || !await file.exists()) return;
    try {
      final decoded = jsonDecode(await file.readAsString());
      value = BroadcastSettings.fromJson(decoded);
    } catch (error, stackTrace) {
      _log.warning('load_failed', error: error, stackTrace: stackTrace);
    }
  }

  /// 更新并落盘；界面先变，写盘失败不回滚。
  Future<void> update(BroadcastSettings next) async {
    value = next;
    final file = await _file();
    if (file == null) return;
    try {
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(jsonEncode(next.toJson()), flush: true);
      if (await file.exists()) await file.delete();
      await temporary.rename(file.path);
    } catch (error, stackTrace) {
      _log.warning('save_failed', error: error, stackTrace: stackTrace);
    }
  }

  static Future<File?> _file() async {
    try {
      final base = await AppDirectories.applicationSupport();
      final dir = Directory('${base.path}${Platform.pathSeparator}settings');
      if (!await dir.exists()) await dir.create(recursive: true);
      return File('${dir.path}${Platform.pathSeparator}$_fileName');
    } catch (error) {
      _log.debug(
        'storage.unavailable',
        fields: {'error_type': error.runtimeType.toString()},
      );
      // widget 测试等没有平台通道的环境，退化成「没有存储」。
      return null;
    }
  }
}
