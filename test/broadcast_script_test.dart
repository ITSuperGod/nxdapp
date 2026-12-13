import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:xingli/shell/broadcast/broadcast_script.dart';
import 'package:xingli/shell/broadcast/broadcast_settings.dart';

void main() {
  group('spokenTime', () {
    test('整点省略分钟', () {
      expect(spokenTime('08:00'), '8点');
      expect(spokenTime('18:00'), '18点');
    });

    test('非整点带分钟', () {
      expect(spokenTime('09:40'), '9点40分');
      expect(spokenTime('21:05'), '21点5分');
    });

    test('非法格式返回 null', () {
      expect(spokenTime(''), isNull);
      expect(spokenTime('8'), isNull);
      expect(spokenTime('24:00'), isNull);
      expect(spokenTime('08:60'), isNull);
    });
  });

  group('BroadcastWeatherInfo', () {
    test('温度区间、风向风力与湿度拼成一句', () {
      const weather = BroadcastWeatherInfo(
        city: '南京市',
        description: '多云',
        tempMax: 8,
        tempMin: 1,
        humidity: 94,
        windDirection: '东南风',
        windPower: '5-6',
      );
      expect(weather.sentence(), '南京市今天多云，气温 1 到 8 摄氏度，东南风 5 到 6 级，湿度 94%。');
    });

    test('负温度读作零下', () {
      const weather = BroadcastWeatherInfo(
        city: '南京',
        description: '小雪',
        tempMax: -1,
        tempMin: -6,
      );
      expect(weather.sentence(), '南京今天小雪，气温 零下 6 到 零下 1 摄氏度。');
    });

    test('缺湿度与风时只保留温度和天气', () {
      const weather = BroadcastWeatherInfo(
        city: '南京',
        description: '晴',
        temperature: 12,
      );
      expect(weather.sentence(), '南京今天晴，气温 12 摄氏度。');
    });

    test('明天预报附在后面', () {
      const weather = BroadcastWeatherInfo(
        city: '南京',
        description: '多云',
        temperature: 5,
        tomorrowDescription: '小雨',
        tomorrowTempMax: 6,
        tomorrowTempMin: 0,
      );
      expect(weather.sentence(), '南京今天多云，气温 5 摄氏度。明天小雨，0 到 6 度。');
    });
  });

  test('课程与考试按时间顺序朗读', () {
    const course = BroadcastCourseInfo(
      name: '高等数学',
      start: '08:00',
      end: '09:40',
      location: '明德楼 101',
    );
    const exam = BroadcastExamInfo(
      title: '大学物理',
      start: '14:00',
      location: '文德楼 203',
    );
    expect(course.sentence(), '8点 到 9点40分，高等数学，在 明德楼 101。');
    expect(exam.sentence(), '今天 14点 有 大学物理 考试，地点 文德楼 203。');
  });

  group('composeBroadcast', () {
    final now = DateTime(2026, 12, 13, 9);

    test('按勾选顺序拼出天气、课程、待办与音乐', () {
      final settings = const BroadcastSettings();
      final plan = composeBroadcast(
        now: now,
        settings: settings,
        weather: const BroadcastWeatherInfo(
          city: '南京',
          description: '多云',
          temperature: 5,
        ),
        courses: const [
          BroadcastCourseInfo(name: '高等数学', start: '08:00', end: '09:40'),
        ],
        exams: const [BroadcastExamInfo(title: '大学物理', start: '14:00')],
        todos: const ['交作业', '买牛奶'],
        music: const BroadcastMusicPick(
          query: '晴天',
          title: '晴天',
          artist: '周杰伦',
        ),
      );
      expect(plan, isNotNull);
      expect(plan!.greeting, '早上好。');
      expect(plan.segments.map((segment) => segment.part), [
        BroadcastPart.weather,
        BroadcastPart.courses,
        BroadcastPart.todos,
        BroadcastPart.music,
      ]);
      expect(plan.spokenText, contains('南京今天多云'));
      expect(plan.spokenText, contains('今天有 1 门课。'));
      expect(plan.spokenText, contains('今天有 2 项待办：交作业、买牛奶。'));
      expect(plan.spokenText, contains('今天推荐听听 周杰伦 的《晴天》。'));
    });

    test('全部关掉时不产生文稿', () {
      final plan = composeBroadcast(
        now: now,
        settings: const BroadcastSettings(
          weatherEnabled: false,
          coursesEnabled: false,
          todosEnabled: false,
          musicEnabled: false,
        ),
      );
      expect(plan, isNull);
    });

    test('课程上完时给出结束提示', () {
      final plan = composeBroadcast(
        now: now,
        settings: const BroadcastSettings(
          weatherEnabled: false,
          coursesEnabled: true,
          todosEnabled: false,
          musicEnabled: false,
        ),
        coursesFinished: true,
      );
      expect(plan!.segments.single.text, '今天的课已经上完了。');
    });

    test('今天没有课也没有考试时说明空档', () {
      final plan = composeBroadcast(
        now: now,
        settings: const BroadcastSettings(
          weatherEnabled: false,
          coursesEnabled: true,
          todosEnabled: false,
          musicEnabled: false,
        ),
      );
      expect(plan!.segments.single.text, '今天没有课程和考试安排。');
    });

    test('天气开启但获取失败时跳过天气段', () {
      final plan = composeBroadcast(
        now: now,
        settings: const BroadcastSettings(
          weatherEnabled: true,
          coursesEnabled: false,
          todosEnabled: true,
          musicEnabled: false,
        ),
        weather: null,
      );
      expect(plan!.segments.single.part, BroadcastPart.todos);
    });

    test('没有可播放曲目时不产生音乐段', () {
      final plan = composeBroadcast(
        now: now,
        settings: const BroadcastSettings(
          weatherEnabled: false,
          coursesEnabled: false,
          todosEnabled: false,
          musicEnabled: true,
        ),
        music: null,
      );
      expect(plan, isNull);
    });
  });

  group('BroadcastMusicPick', () {
    test('有歌手时读出歌手与歌名', () {
      const pick = BroadcastMusicPick(
        query: '晴天',
        title: '晴天 (Live)',
        artist: '周杰伦',
      );
      expect(pick.sentence(), '今天推荐听听 周杰伦 的《晴天 (Live)》。');
    });

    test('没有歌手时只读歌名', () {
      const pick = BroadcastMusicPick(query: '卡农', title: '卡农');
      expect(pick.sentence(), '今天推荐听听《卡农》。');
    });
  });

  group('dailyMusicQuery', () {
    test('同一天结果稳定，不同天会轮换', () {
      const settings = BroadcastSettings(favoriteSongs: ['晴天', '稻香']);
      final first = dailyMusicQuery(settings, DateTime(2026, 12, 13));
      final again = dailyMusicQuery(settings, DateTime(2026, 12, 13, 23));
      final next = dailyMusicQuery(settings, DateTime(2026, 12, 14));
      expect(first, again);
      expect(first, isNot(next));
    });

    test('没有偏好时从默认曲目池里取一首', () {
      const settings = BroadcastSettings();
      final query = dailyMusicQuery(settings, DateTime(2026, 12, 13));
      expect(defaultMusicQueries, contains(query));
    });

    test('歌曲优先于歌手', () {
      const settings = BroadcastSettings(
        favoriteSongs: ['晴天'],
        favoriteArtists: ['李健'],
      );
      expect(dailyMusicQuery(settings, DateTime(2026, 12, 13)), '晴天');
    });
  });

  group('musicQueryPool', () {
    test('歌曲在前、歌手其次、内置精选取底且去重', () {
      const settings = BroadcastSettings(
        favoriteSongs: ['晴天', '卡农'],
        favoriteArtists: ['李健'],
      );
      final pool = musicQueryPool(settings);
      expect(pool.take(3), ['晴天', '卡农', '李健']);
      expect(pool.length, greaterThan(3));
      expect(pool.where((query) => query == '卡农').length, 1);
    });

    test('没有偏好时只用内置精选', () {
      expect(musicQueryPool(const BroadcastSettings()), defaultMusicQueries);
    });
  });

  group('MusicQueryRotation', () {
    test('一轮内不重复，用完自动洗牌', () {
      final rotation = MusicQueryRotation(random: Random(7));
      const pool = ['甲', '乙', '丙'];
      final first = <String>{
        rotation.next(pool: pool)!,
        rotation.next(pool: pool)!,
        rotation.next(pool: pool)!,
      };
      expect(first, {'甲', '乙', '丙'});
      expect(pool, contains(rotation.next(pool: pool)!));
    });

    test('不会立刻重复当前这首', () {
      final rotation = MusicQueryRotation(random: Random(1));
      const pool = ['甲', '乙'];
      for (var i = 0; i < 12; i++) {
        expect(rotation.next(pool: pool, avoid: '甲'), '乙');
      }
    });

    test('池子只有一首时仍能返回它', () {
      final rotation = MusicQueryRotation(random: Random(1));
      expect(rotation.next(pool: const ['甲'], avoid: '甲'), '甲');
    });

    test('空池子返回 null', () {
      expect(MusicQueryRotation().next(pool: const []), isNull);
    });
  });
}
