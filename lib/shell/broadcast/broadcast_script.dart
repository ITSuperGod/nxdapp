/// 今日播报的文稿拼装。
///
/// 这里只做纯数据到中文句子的转换，不依赖 Flutter、网络或课表控制器，
/// 方便单元测试；实际数据由首页从日历、课表与天气客户端取出后传入。
library;

import 'dart:math';

import 'broadcast_settings.dart';

/// 播报内容分段；勾选开关与这里的枚举一一对应。
enum BroadcastPart { weather, courses, couple, todos, music }

/// 天气播报需要的字段，来自 `weather.php`。
class BroadcastWeatherInfo {
  const BroadcastWeatherInfo({
    required this.city,
    required this.description,
    this.temperature,
    this.tempMax,
    this.tempMin,
    this.humidity,
    this.windDirection = '',
    this.windPower = '',
    this.tomorrowDescription = '',
    this.tomorrowTempMax,
    this.tomorrowTempMin,
  });

  final String city;
  final String description;
  final num? temperature;
  final num? tempMax;
  final num? tempMin;
  final num? humidity;
  final String windDirection;
  final String windPower;
  final String tomorrowDescription;
  final num? tomorrowTempMax;
  final num? tomorrowTempMin;

  /// 「南京今天多云，气温 1 到 8 摄氏度，东南风 5 到 6 级，湿度 94%。」
  String sentence() {
    final phrases = <String>[];
    final desc = description.trim();
    phrases.add('$city今天${desc.isEmpty ? '天气暂缺' : desc}');
    final range = _temperatureRange(tempMin, tempMax);
    if (range != null) {
      phrases.add('气温 $range 摄氏度');
    } else if (temperature != null) {
      phrases.add('气温 ${_degrees(temperature!)} 摄氏度');
    }
    final wind = _wind();
    if (wind != null) phrases.add(wind);
    final humidityText = _humidity();
    if (humidityText != null) phrases.add(humidityText);
    final buffer = StringBuffer(phrases.join('，'))..write('。');
    final tomorrow = _tomorrow();
    if (tomorrow != null) buffer.write(tomorrow);
    return buffer.toString();
  }

  String? _wind() {
    final direction = windDirection.trim();
    final power = windPower.trim();
    if (direction.isEmpty && power.isEmpty) return null;
    if (power.isEmpty) return direction;
    final normalized = power.replaceAll(RegExp(r'\s*[-~–]\s*'), ' 到 ');
    return '$direction $normalized 级';
  }

  String? _humidity() {
    final value = humidity;
    if (value == null || !value.isFinite || value <= 0) return null;
    return '湿度 ${value.round()}%';
  }

  String? _tomorrow() {
    final desc = tomorrowDescription.trim();
    if (desc.isEmpty) return null;
    final range = _temperatureRange(tomorrowTempMin, tomorrowTempMax);
    return range == null ? '明天$desc。' : '明天$desc，$range 度。';
  }

  static String? _temperatureRange(num? min, num? max) {
    if (min == null || max == null) return null;
    if (min == max) return _degrees(max);
    return '${_degrees(min)} 到 ${_degrees(max)}';
  }

  /// 负温度说成「零下 4」，避免系统语音把「-4」读成「减四」。
  static String _degrees(num value) {
    final rounded = value.round();
    return rounded < 0 ? '零下 ${-rounded}' : '$rounded';
  }
}

/// 今天的一节课；时间为 'HH:mm'，缺失时留空。
class BroadcastCourseInfo {
  const BroadcastCourseInfo({
    required this.name,
    this.start = '',
    this.end = '',
    this.location = '',
  });

  final String name;
  final String start;
  final String end;
  final String location;

  String sentence() {
    final buffer = StringBuffer();
    final from = spokenTime(start);
    final to = spokenTime(end);
    if (from != null && to != null) {
      buffer.write('$from 到 $to，');
    } else if (from != null) {
      buffer.write('$from，');
    }
    buffer.write(name);
    if (location.trim().isNotEmpty) buffer.write('，在 ${location.trim()}');
    buffer.write('。');
    return buffer.toString();
  }
}

/// 今天的一场考试。
class BroadcastExamInfo {
  const BroadcastExamInfo({
    required this.title,
    this.start = '',
    this.location = '',
  });

  final String title;
  final String start;
  final String location;

  String sentence() {
    final buffer = StringBuffer('今天 ');
    final at = spokenTime(start);
    if (at != null) buffer.write('$at ');
    buffer.write('有 $title 考试');
    if (location.trim().isNotEmpty) buffer.write('，地点 ${location.trim()}');
    buffer.write('。');
    return buffer.toString();
  }
}

/// 今日推荐音乐：查询词用于请求音源，[title] / [artist] 是实际可播放的曲目。
///
/// 免费音源通常拿不到热门原唱，[title] 与 [artist] 必须如实反映真正会播放的
/// 那一版（例如现场版、翻唱），不能冒用原唱。
class BroadcastMusicPick {
  const BroadcastMusicPick({
    required this.query,
    required this.title,
    this.artist = '',
  });

  final String query;
  final String title;
  final String artist;

  String sentence() {
    final performer = artist.trim();
    if (performer.isEmpty) return '今天推荐听听《$title》。';
    return '今天推荐听听 $performer 的《$title》。';
  }
}

/// 播报的一段（天气 / 课程与考试 / 待办 / 音乐）。
class BroadcastSegment {
  const BroadcastSegment({
    required this.part,
    required this.title,
    required this.text,
  });

  final BroadcastPart part;
  final String title;
  final String text;
}

/// 完整播报文稿。
class BroadcastPlan {
  const BroadcastPlan({required this.greeting, required this.segments});

  final String greeting;
  final List<BroadcastSegment> segments;

  bool get isEmpty => segments.isEmpty;

  String get spokenText =>
      '$greeting${segments.map((segment) => segment.text).join()}';
}

/// 按设置的勾选与当前数据拼出播报文稿；没有任何可播内容时返回 null。
BroadcastPlan? composeBroadcast({
  required DateTime now,
  required BroadcastSettings settings,
  BroadcastWeatherInfo? weather,
  List<BroadcastCourseInfo> courses = const <BroadcastCourseInfo>[],
  List<BroadcastCourseInfo> partnerCourses = const <BroadcastCourseInfo>[],
  List<BroadcastExamInfo> exams = const <BroadcastExamInfo>[],
  List<String> todos = const <String>[],
  bool coursesFinished = false,
  BroadcastMusicPick? music,
}) {
  final segments = <BroadcastSegment>[];

  if (settings.weatherEnabled && weather != null) {
    segments.add(
      BroadcastSegment(
        part: BroadcastPart.weather,
        title: '天气',
        text: weather.sentence(),
      ),
    );
  }

  if (settings.coursesEnabled) {
    final buffer = StringBuffer();
    if (courses.isEmpty) {
      if (exams.isEmpty) {
        buffer.write(coursesFinished ? '今天的课已经上完了。' : '今天没有课程和考试安排。');
      } else {
        buffer.write('今天没有课程，');
      }
    } else {
      buffer.write('今天有 ${courses.length} 门课。');
      for (final course in courses) {
        buffer.write(course.sentence());
      }
    }
    for (final exam in exams) {
      buffer.write(exam.sentence());
    }
    segments.add(
      BroadcastSegment(
        part: BroadcastPart.courses,
        title: '课程与考试',
        text: buffer.toString(),
      ),
    );
  }

  if (settings.coursesEnabled &&
      settings.coupleEnabled &&
      partnerCourses.isNotEmpty) {
    final buffer = StringBuffer('对方今天有 ${partnerCourses.length} 门课。');
    for (final course in partnerCourses) {
      buffer.write(course.sentence());
    }
    segments.add(
      BroadcastSegment(
        part: BroadcastPart.couple,
        title: 'TA 的课',
        text: buffer.toString(),
      ),
    );
  }

  if (settings.todosEnabled) {
    final text = todos.isEmpty
        ? '今天没有待办。'
        : '今天有 ${todos.length} 项待办：${todos.join('、')}。';
    segments.add(
      BroadcastSegment(part: BroadcastPart.todos, title: '待办', text: text),
    );
  }

  if (settings.musicEnabled && music != null) {
    segments.add(
      BroadcastSegment(
        part: BroadcastPart.music,
        title: '今日推荐音乐',
        text: music.sentence(),
      ),
    );
  }

  if (segments.isEmpty) return null;
  return BroadcastPlan(greeting: _greeting(now), segments: segments);
}

/// 免费音源里能拿到完整版本的默认曲目池；同一天固定取一首。
///
/// 这里只放纯音乐与传唱度高的曲目：热门原唱大多需要会员，解析会落到现场版或
/// 翻唱，界面上会如实显示实际播放的那一版。
const List<String> defaultMusicQueries = <String>[
  '卡农',
  '梦中的婚礼',
  '天空之城',
  'River Flows in You',
  '菊次郎的夏天',
  '起风了',
  '晴天',
  '江南',
  '十年',
  '小幸运',
  '夜空中最亮的星',
  '成都',
];

/// 今天要解析的查询词：优先喜欢的歌曲，其次喜欢的歌手，最后是默认曲目池。
///
/// 查询词只用于请求音源服务，不涉及任何个人数据。
String dailyMusicQuery(BroadcastSettings settings, DateTime date) {
  final day = DateTime(
    date.year,
    date.month,
    date.day,
  ).difference(DateTime(2000, 1, 1)).inDays;
  if (settings.favoriteSongs.isNotEmpty) {
    return settings.favoriteSongs[_index(day, settings.favoriteSongs.length)];
  }
  if (settings.favoriteArtists.isNotEmpty) {
    return settings.favoriteArtists[_index(
      day,
      settings.favoriteArtists.length,
    )];
  }
  return defaultMusicQueries[_index(day, defaultMusicQueries.length)];
}

/// 「下一首」的候选查询词：喜欢的歌曲 → 喜欢的歌手 → 内置精选，去重保序。
///
/// 喜欢的歌曲和歌手排在前面，但只有这两类时也能一直往下点，所以内置精选始终兜底。
List<String> musicQueryPool(BroadcastSettings settings) {
  final pool = <String>[];
  final seen = <String>{};
  for (final item in <String>[
    ...settings.favoriteSongs,
    ...settings.favoriteArtists,
    ...defaultMusicQueries,
  ]) {
    final text = item.trim();
    if (text.isEmpty || !seen.add(text)) continue;
    pool.add(text);
  }
  return pool;
}

/// 一轮内不重复的随机点歌机；一轮用完后重新洗牌，不会立刻重复当前这首。
class MusicQueryRotation {
  MusicQueryRotation({Random? random}) : _random = random ?? Random();

  final Random _random;
  final List<String> _pending = <String>[];

  /// 取下一首的查询词；[avoid] 通常是正在播放的那首，避免连点两次听到同一首。
  ///
  /// 池子为空时返回 null。
  String? next({required List<String> pool, String? avoid}) {
    if (pool.isEmpty) return null;
    // 用户改了喜好后，池子里已经没有的查询词直接丢掉。
    if (_pending.isNotEmpty) _pending.removeWhere((q) => !pool.contains(q));
    final limit = pool.length * 2 + 2;
    for (var attempt = 0; attempt < limit; attempt++) {
      if (_pending.isEmpty) {
        _pending
          ..clear()
          ..addAll(pool)
          ..shuffle(_random);
      }
      final candidate = _pending.removeAt(0);
      if (candidate != avoid) return candidate;
    }
    // 池子里只有正在播的那一首时，只能再播一次。
    return pool.firstWhere((query) => query != avoid, orElse: () => pool.first);
  }
}

int _index(int day, int length) {
  final remainder = day % length;
  return remainder < 0 ? remainder + length : remainder;
}

String _greeting(DateTime now) {
  if (now.hour < 11) return '早上好。';
  if (now.hour < 14) return '中午好。';
  if (now.hour < 18) return '下午好。';
  return '晚上好。';
}

/// 'HH:mm' → 「8点」「8点30分」；格式不对返回 null。
String? spokenTime(String raw) {
  final parts = raw.trim().split(':');
  if (parts.length != 2) return null;
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour == null || minute == null) return null;
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
  if (minute == 0) return '$hour点';
  return '$hour点$minute分';
}
