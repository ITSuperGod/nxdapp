import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/logging/app_log.dart';
import '../../mini_apps/calendar/calendar_controller.dart';
import '../../mini_apps/timetable/timetable_controller.dart';
import '../../mini_apps/timetable/timetable_couple.dart';
import '../../mini_apps/timetable/timetable_models.dart';
import 'broadcast_music.dart';
import 'broadcast_script.dart';
import 'broadcast_settings.dart';
import 'broadcast_tts.dart';
import 'broadcast_voice.dart';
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

  /// 本次播报推荐的那一首；自然播完后自动播放，其他情况清空。
  BroadcastMusicPick? _musicPick;
  StreamSubscription<BroadcastTtsEvent>? _ttsSubscription;

  /// 在线音色的播放代次：停止或重新播报时自增，让在飞的结果作废。
  int _onlineToken = 0;

  /// 播报准备代次：停止或重新开始时自增，让在途的 start 在下一个 await 后退出。
  int _runToken = 0;

  /// 当前是否由在线音色播放；此时忽略本机 TTS 的迟到事件。
  bool _usingOnline = false;

  BroadcastPhase get phase => _phase;
  BroadcastPlan? get plan => _plan;

  /// 上一次播报时天气是否获取失败（仅用于界面提示）。
  bool get weatherUnavailable => _weatherUnavailable;

  /// 准备并开始播报；重复点击会先停止上一段。
  Future<BroadcastStartOutcome> start() async {
    if (_busy) {
      return const BroadcastStartOutcome(started: false);
    }
    _busy = true;
    final token = ++_runToken;
    try {
      if (_phase == BroadcastPhase.speaking) {
        // 先作废旧播放，再等待原生停止，避免旧播放的完成回调结束新一轮。
        _musicPick = null;
        _onlineToken++;
        await BroadcastTts.instance.stop();
        if (token != _runToken) {
          return const BroadcastStartOutcome(started: false);
        }
        await BroadcastSpeechPlayer.instance.stop();
        if (token != _runToken) {
          return const BroadcastStartOutcome(started: false);
        }
      }
      // 音乐与语音不能同时占用音频通道，播报优先。
      if (BroadcastMusicController.instance.phase != BroadcastMusicPhase.idle) {
        await BroadcastMusicController.instance.stop();
        if (token != _runToken) {
          return const BroadcastStartOutcome(started: false);
        }
      }
      _plan = null;
      _musicPick = null;
      _weatherUnavailable = false;
      _usingOnline = false;
      _phase = BroadcastPhase.preparing;
      notifyListeners();
      final settings = BroadcastSettingsController.instance;
      await settings.load();
      if (token != _runToken) {
        return const BroadcastStartOutcome(started: false);
      }
      final value = settings.value;
      // 在线音色由服务端合成，不依赖本机是否装了中文语音包。
      final online = BroadcastVoice.isOnlineId(value.voiceId);
      if (!online && !await BroadcastTts.instance.available()) {
        if (token != _runToken) {
          return const BroadcastStartOutcome(started: false);
        }
        return const BroadcastStartOutcome(
          started: false,
          message: '当前设备暂不支持语音播报',
        );
      }
      if (token != _runToken) {
        return const BroadcastStartOutcome(started: false);
      }
      final now = DateTime.now();

      final calendar = CalendarController.instance;
      final timetable = TimetableController.instance;
      await calendar.ensureStarted();
      if (token != _runToken) {
        return const BroadcastStartOutcome(started: false);
      }
      await timetable.ensureStarted();
      if (token != _runToken) {
        return const BroadcastStartOutcome(started: false);
      }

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
      final partnerCourses = <BroadcastCourseInfo>[];
      if (value.coursesEnabled && value.coupleEnabled) {
        // 情侣课表是可选项：没连接或读取失败时只是少一段，不影响其余播报。
        try {
          await timetable.refreshCouplePartnerStatus();
          if (token != _runToken) {
            return const BroadcastStartOutcome(started: false);
          }
          await timetable.ensureCoupleLoaded();
          if (token != _runToken) {
            return const BroadcastStartOutcome(started: false);
          }
          final couple = timetable.coupleController;
          if (couple != null) {
            final mine = <String>{
              for (final item in remaining)
                '${item.slot.startNode}-${courseDisplayName(course: item.course, slot: item.slot)}',
            };
            for (final (course, slot) in coupleItemsOnDate(
              timetable,
              couple,
              today,
            )) {
              final name = courseDisplayName(course: course, slot: slot);
              final bounds = couple.timeForSlot(course, slot, date: today);
              if (bounds.end != null && _minutesOf(bounds.end!) <= nowMinutes) {
                continue;
              }
              // 一起上的课刚才已经念过，别重复。
              if (mine.contains('${slot.startNode}-$name')) continue;
              partnerCourses.add(
                BroadcastCourseInfo(
                  name: name,
                  start: bounds.start ?? '',
                  end: bounds.end ?? '',
                  location: slot.location,
                ),
              );
            }
          }
        } catch (error, stackTrace) {
          if (token == _runToken) {
            _log.warning(
              'couple_courses_failed',
              error: error,
              stackTrace: stackTrace,
            );
          }
        }
      }
      if (token != _runToken) {
        return const BroadcastStartOutcome(started: false);
      }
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
        if (token != _runToken) {
          return const BroadcastStartOutcome(started: false);
        }
      }

      // 音乐解析要多打两次上游，失败不影响其它段落。
      BroadcastMusicPick? music;
      if (value.musicEnabled) {
        final query = dailyMusicQuery(value, now);
        final musicTrack = await BroadcastMusicController.instance.resolve(
          query,
        );
        if (token != _runToken) {
          return const BroadcastStartOutcome(started: false);
        }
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
        partnerCourses: partnerCourses,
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
      _musicPick = music;
      var notice = _weatherUnavailable ? '天气获取失败，其余内容照常播报' : null;
      if (online) {
        try {
          final bytes = await BroadcastVoiceClient.instance.synthesize(
            text: plan.spokenText,
            voice: value.voiceId,
            rate: value.speechRate,
          );
          if (token != _runToken) {
            return const BroadcastStartOutcome(started: false);
          }
          _usingOnline = true;
          _startSpeaking();
          unawaited(_playOnline(bytes, ++_onlineToken));
        } on BroadcastVoiceException catch (error) {
          if (token != _runToken) {
            return const BroadcastStartOutcome(started: false);
          }
          _log.warning(
            'online_voice_failed',
            fields: {'reason': error.message},
          );
          // 在线音色挂了不能连累播报本身：回落到系统语音，并如实提示。
          final fallback = await _speakWithSystem(
            plan.spokenText,
            value,
            token,
          );
          if (token != _runToken) {
            return const BroadcastStartOutcome(started: false);
          }
          if (fallback != null) {
            return BroadcastStartOutcome(started: false, message: fallback);
          }
          notice = '在线音色不可用，已改用系统语音';
        }
      } else {
        final failed = await _speakWithSystem(plan.spokenText, value, token);
        if (token != _runToken) {
          return const BroadcastStartOutcome(started: false);
        }
        if (failed != null) {
          return BroadcastStartOutcome(started: false, message: failed);
        }
      }
      return BroadcastStartOutcome(started: true, message: notice);
    } catch (error, stackTrace) {
      if (token == _runToken) {
        _log.warning('start_failed', error: error, stackTrace: stackTrace);
        return const BroadcastStartOutcome(
          started: false,
          message: '播报准备失败，请稍后重试',
        );
      }
      return const BroadcastStartOutcome(started: false);
    } finally {
      // 已被 stop 或新一轮 start 取代时，不再触碰它们维护的状态与 _busy。
      if (token == _runToken) {
        _busy = false;
        if (_phase == BroadcastPhase.preparing) {
          _phase = BroadcastPhase.idle;
          notifyListeners();
        }
      }
    }
  }

  /// 停止当前播报并回到空闲。
  Future<void> stop() async {
    final hadWork = _busy || _phase != BroadcastPhase.idle;
    _runToken++;
    _busy = false;
    // 用户主动停止时不再自动续播音乐。
    _musicPick = null;
    _onlineToken++;
    _usingOnline = false;
    if (_phase != BroadcastPhase.idle) {
      _phase = BroadcastPhase.idle;
      notifyListeners();
    }
    if (!hadWork) return;
    await BroadcastTts.instance.stop();
    await BroadcastSpeechPlayer.instance.stop();
  }

  /// 用系统 TTS 播报；成功返回 null，失败返回可直接展示的原因。
  Future<String?> _speakWithSystem(
    String text,
    BroadcastSettings value,
    int token,
  ) async {
    try {
      if (!await BroadcastTts.instance.available()) return '当前设备暂不支持语音播报';
      if (token != _runToken) return null;
      _usingOnline = false;
      _subscribeTts();
      // 先进入 speaking 并订阅事件，再调用 speak，避免 done/error 事件早于状态切换。
      _startSpeaking();
      await BroadcastTts.instance.speak(text, rate: value.speechRate);
      return null;
    } on BroadcastTtsException catch (error) {
      if (token == _runToken) {
        _log.warning('speak_failed', fields: {'reason': error.message});
        if (_phase == BroadcastPhase.speaking) _finish();
      }
      return error.message;
    } catch (error, stackTrace) {
      if (token == _runToken) {
        _log.warning('speak_failed', error: error, stackTrace: stackTrace);
        if (_phase == BroadcastPhase.speaking) _finish();
      }
      return '语音播报启动失败，请稍后重试';
    }
  }

  void _startSpeaking() {
    if (_phase == BroadcastPhase.speaking) return;
    _phase = BroadcastPhase.speaking;
    notifyListeners();
  }

  /// 播放在线音色合成好的整段音频；播完再接着放音乐。
  Future<void> _playOnline(Uint8List bytes, int token) async {
    var completed = false;
    try {
      await BroadcastSpeechPlayer.instance.play(bytes);
      completed = !BroadcastSpeechPlayer.instance.stopped;
    } catch (error, stackTrace) {
      _log.warning('online_play_failed', error: error, stackTrace: stackTrace);
    }
    if (token != _onlineToken) return;
    if (_phase != BroadcastPhase.speaking) return;
    _finish();
    if (completed) _autoplayMusic();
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
    // 在线音色播放时，或新一轮仍在准备时，本机 TTS 的迟到事件忽略。
    if (_usingOnline || _phase != BroadcastPhase.speaking) return;
    switch (event.type) {
      case BroadcastTtsEventType.start:
        if (_phase != BroadcastPhase.speaking) {
          _phase = BroadcastPhase.speaking;
          notifyListeners();
        }
      case BroadcastTtsEventType.done:
        // 自然播完：接着放今天推荐的音乐，像播完节目单再上背景音乐。
        _finish();
        _autoplayMusic();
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
        // 用户主动停止或播报失败时不自动续播音乐。
        _musicPick = null;
        _finish();
    }
  }

  /// 播报结束后自动播放今天推荐的那一首；只自动播一次。
  void _autoplayMusic() {
    final pick = _musicPick;
    _musicPick = null;
    if (pick == null) return;
    unawaited(BroadcastMusicController.instance.play(query: pick.query));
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

/// 'HH:mm' 转成当天分钟数；格式不对时按「还没结束」处理，避免漏播。
int _minutesOf(String clock) {
  final parts = clock.split(':');
  if (parts.length != 2) return 24 * 60;
  final hour = int.tryParse(parts[0]);
  final minute = int.tryParse(parts[1]);
  if (hour == null || minute == null) return 24 * 60;
  return hour * 60 + minute;
}
