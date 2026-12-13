import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/logging/app_log.dart';
import '../../mini_apps/calendar/calendar_controller.dart';
import '../../mini_apps/timetable/timetable_controller.dart';
import '../../mini_apps/timetable/timetable_models.dart';
import 'broadcast_music.dart';
import 'broadcast_script.dart';
import 'broadcast_settings.dart';
import 'broadcast_tts.dart';
import 'broadcast_weather.dart';

/// 播报当前阶段。
enum BroadcastPhase { idle, preparing, speaking }

/// 点一次播报按钮的结果；[message] 非空时由界面提示用户。
class BroadcastStartOutcome {
  const BroadcastStartOutcome({required this.started, this.message});

  final bool started;
  final String? message;
}

/// 今日播报的编排：取本机数据 → 拼文稿 → 交给系统语音合成。
///
/// 数据只在本机拼装，不会把课程名、待办或考试信息发给任何服务；网络请求只有
/// 天气（只发送设置里填写的城市名）。
class BroadcastController extends ChangeNotifier {
  BroadcastController._();

  static final instance = BroadcastController._();
  static final _log = AppLog.logger('broadcast');
  final BroadcastWeatherClient _weather = BroadcastWeatherClient();

  BroadcastPhase _phase = BroadcastPhase.idle;
  BroadcastPlan? _plan;
  bool _busy = false;
  bool _weatherUnavailable = false;
  StreamSubscription<BroadcastTtsEvent>? _ttsSubscription;

  BroadcastPhase get phase => _phase;
  BroadcastPlan? get plan => _plan;

  /// 上一次播报时天气是否获取失败（仅用于界面提示）。
  bool get weatherUnavailable => _weatherUnavailable;

  /// 准备并开始播报；重复点击会先停止上一段。
  Future<BroadcastStartOutcome> start() async {
    if (_busy) {
      return const BroadcastStartOutcome(started: false);
    }
    if (_phase == BroadcastPhase.speaking) {
      await BroadcastTts.instance.stop();
    }
    // 音乐与语音不能同时占用音频通道，播报优先。
    if (BroadcastMusicController.instance.phase != BroadcastMusicPhase.idle) {
      await BroadcastMusicController.instance.stop();
    }
    _busy = true;
    _plan = null;
    _weatherUnavailable = false;
    _phase = BroadcastPhase.preparing;
    notifyListeners();
    try {
      if (!await BroadcastTts.instance.available()) {
        return const BroadcastStartOutcome(
          started: false,
          message: '当前设备暂不支持语音播报',
        );
      }
      final settings = BroadcastSettingsController.instance;
      await settings.load();
      final value = settings.value;
      final now = DateTime.now();

      final calendar = CalendarController.instance;
      final timetable = TimetableController.instance;
      await calendar.ensureStarted();
      await timetable.ensureStarted();

      final today = DateTime(now.year, now.month, now.day);
      final items = timetable.todayCourses(now: now);
      final remaining = [
        for (final item in items)
          if (item.status != TodayCourseStatus.done) item,
      ];
      final coursesFinished = items.isNotEmpty && remaining.isEmpty;
      final courses = <BroadcastCourseInfo>[];
      for (final item in remaining) {
        final bounds = timetable.timeForSlot(
          item.course,
          item.slot,
          date: today,
        );
        courses.add(
          BroadcastCourseInfo(
            name: courseDisplayName(course: item.course, slot: item.slot),
            start: bounds.start ?? '',
            end: bounds.end ?? '',
            location: item.slot.location,
          ),
        );
      }
      final nowMinutes = now.hour * 60 + now.minute;
      final exams = <BroadcastExamInfo>[
        for (final event in timetable.scheduleEventsOn(today))
          if (event.isExam && event.end.totalMinutes >= nowMinutes)
            BroadcastExamInfo(
              title: event.title,
              start: event.start.format(),
              location: event.location,
            ),
      ];
      final todos = <String>[
        for (final todo in calendar.todos)
          if (!todo.done && todo.isOn(today)) todo.title,
      ];

      BroadcastWeatherInfo? weather;
      if (value.weatherEnabled && value.city.trim().isNotEmpty) {
        try {
          weather = await _weather.fetch(value.city);
        } on BroadcastWeatherException catch (error) {
          _weatherUnavailable = true;
          _log.debug('weather_skipped', fields: {'reason': error.message});
        }
      }

      // 音乐解析要多打两次上游，失败不影响其它段落。
      BroadcastMusicPick? music;
      if (value.musicEnabled) {
        final query = dailyMusicQuery(value, now);
        final musicTrack = await BroadcastMusicController.instance.resolve(
          query,
        );
        if (musicTrack != null) {
          music = BroadcastMusicPick(
            query: query,
            title: musicTrack.title,
            artist: musicTrack.artist,
          );
        }
      }

      final plan = composeBroadcast(
        now: now,
        settings: value,
        weather: weather,
        courses: courses,
        exams: exams,
        todos: todos,
        coursesFinished: coursesFinished,
        music: music,
      );
      if (plan == null || plan.isEmpty) {
        return BroadcastStartOutcome(
          started: false,
          message: value.hasAnyContent ? '今天没有可播报的内容' : '请先在设置里勾选播报内容',
        );
      }

      _plan = plan;
      _subscribeTts();
      try {
        await BroadcastTts.instance.speak(
          plan.spokenText,
          rate: value.speechRate,
        );
      } on BroadcastTtsException catch (error) {
        _log.warning('speak_failed', fields: {'reason': error.message});
        return BroadcastStartOutcome(started: false, message: error.message);
      }
      _phase = BroadcastPhase.speaking;
      notifyListeners();
      return BroadcastStartOutcome(
        started: true,
        message: _weatherUnavailable ? '天气获取失败，其余内容照常播报' : null,
      );
    } catch (error, stackTrace) {
      _log.warning('start_failed', error: error, stackTrace: stackTrace);
      return const BroadcastStartOutcome(
        started: false,
        message: '播报准备失败，请稍后重试',
      );
    } finally {
      _busy = false;
      if (_phase == BroadcastPhase.preparing) {
        _phase = BroadcastPhase.idle;
        notifyListeners();
      }
    }
  }

  /// 停止当前播报并回到空闲。
  Future<void> stop() async {
    if (_phase == BroadcastPhase.idle) return;
    _phase = BroadcastPhase.idle;
    notifyListeners();
    await BroadcastTts.instance.stop();
  }

  void _subscribeTts() {
    _ttsSubscription ??= BroadcastTts.instance.events.listen(
      _onTtsEvent,
      onError: (Object error) {
        _log.debug(
          'tts_stream_error',
          fields: {'type': error.runtimeType.toString()},
        );
        _finish();
      },
    );
  }

  void _onTtsEvent(BroadcastTtsEvent event) {
    switch (event.type) {
      case BroadcastTtsEventType.start:
        if (_phase != BroadcastPhase.speaking) {
          _phase = BroadcastPhase.speaking;
          notifyListeners();
        }
      case BroadcastTtsEventType.done:
      case BroadcastTtsEventType.stopped:
      case BroadcastTtsEventType.unavailable:
      case BroadcastTtsEventType.error:
        if (event.type == BroadcastTtsEventType.error ||
            event.type == BroadcastTtsEventType.unavailable) {
          _log.warning(
            'tts_event_failed',
            fields: {'type': event.type.name, 'reason': event.message},
          );
        }
        _finish();
    }
  }

  void _finish() {
    if (_phase == BroadcastPhase.idle) return;
    _phase = BroadcastPhase.idle;
    notifyListeners();
  }

  @override
  void dispose() {
    _ttsSubscription?.cancel();
    super.dispose();
  }
}
