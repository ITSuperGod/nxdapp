import 'package:flutter_test/flutter_test.dart';
import 'package:xingli/shell/broadcast/broadcast_settings.dart';

void main() {
  group('BroadcastSettings', () {
    test('默认四个内容全开，使用默认女声与南京', () {
      const settings = BroadcastSettings();
      expect(settings.hasAnyContent, isTrue);
      expect(settings.city, '南京');
      expect(settings.speechRate, 1.0);
      expect(settings.voiceId, BroadcastVoice.defaultFemale.id);
    });

    test('JSON 往返保留勾选、城市、语速与偏好列表', () {
      const source = BroadcastSettings(
        weatherEnabled: false,
        coursesEnabled: true,
        todosEnabled: false,
        musicEnabled: true,
        city: '苏州',
        speechRate: 1.4,
        voiceId: 'female_default',
        voiceName: '默认女声',
        favoriteArtists: ['李健'],
        favoriteSongs: ['晴天', '稻香'],
      );
      final restored = BroadcastSettings.fromJson(source.toJson());
      expect(restored.weatherEnabled, isFalse);
      expect(restored.coursesEnabled, isTrue);
      expect(restored.todosEnabled, isFalse);
      expect(restored.musicEnabled, isTrue);
      expect(restored.city, '苏州');
      expect(restored.speechRate, 1.4);
      expect(restored.favoriteArtists, ['李健']);
      expect(restored.favoriteSongs, ['晴天', '稻香']);
    });

    test('损坏或缺失字段回退默认值', () {
      final settings = BroadcastSettings.fromJson({
        'city': '   ',
        'speechRate': '很快',
        'favoriteArtists': '李健',
      });
      expect(settings.city, '南京');
      expect(settings.speechRate, 1.0);
      expect(settings.favoriteArtists, isEmpty);
    });

    test('非 Map 输入回退默认值', () {
      expect(BroadcastSettings.fromJson(null).city, '南京');
      expect(BroadcastSettings.fromJson('x').speechRate, 1.0);
    });

    test('语速超出范围时收敛到 0.5–2.0', () {
      expect(BroadcastSettings.fromJson({'speechRate': 9}).speechRate, 2.0);
      expect(BroadcastSettings.fromJson({'speechRate': 0.1}).speechRate, 0.5);
    });

    test('偏好列表去空白、去重并最多保留 50 项', () {
      final settings = BroadcastSettings.fromJson({
        'favoriteSongs': [
          ' 晴天 ',
          'x' * 41,
          '晴天',
          '',
          '   ',
          for (var i = 0; i < 60; i++) '歌曲$i',
        ],
      });
      expect(settings.favoriteSongs.first, '晴天');
      expect(
        settings.favoriteSongs.where((item) => item == '晴天'),
        hasLength(1),
      );
      expect(settings.favoriteSongs, hasLength(50));
      expect(settings.favoriteSongs, isNot(contains('x' * 41)));
    });

    test('copyWith 只改指定字段', () {
      const source = BroadcastSettings(city: '南京', speechRate: 1.2);
      final next = source.copyWith(todosEnabled: false);
      expect(next.todosEnabled, isFalse);
      expect(next.city, '南京');
      expect(next.speechRate, 1.2);
      expect(next.weatherEnabled, source.weatherEnabled);
    });

    test('在线音色 id 能原样保存与读回', () {
      const source = BroadcastSettings(
        voiceId: 'zh-CN-XiaoxiaoNeural',
        voiceName: '晓晓 · 女声',
      );
      final restored = BroadcastSettings.fromJson(source.toJson());
      expect(restored.voiceId, 'zh-CN-XiaoxiaoNeural');
      expect(restored.voiceName, '晓晓 · 女声');
      expect(BroadcastVoice.isOnlineId(restored.voiceId), isTrue);
    });
  });

  group('BroadcastVoice.isOnlineId', () {
    test('系统音色与空值不算在线音色', () {
      expect(
        BroadcastVoice.isOnlineId(BroadcastVoice.defaultFemale.id),
        isFalse,
      );
      expect(BroadcastVoice.isOnlineId(''), isFalse);
    });

    test('edge-tts 音色名算在线音色', () {
      expect(BroadcastVoice.isOnlineId('zh-CN-YunxiNeural'), isTrue);
    });
  });
}
