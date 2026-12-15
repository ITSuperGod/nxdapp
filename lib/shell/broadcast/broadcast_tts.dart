import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 播报状态事件。
enum BroadcastTtsEventType { start, done, stopped, unavailable, error }

class BroadcastTtsEvent {
  const BroadcastTtsEvent(this.type, {this.message = ''});

  final BroadcastTtsEventType type;
  final String message;
}

/// 系统语音合成桥（Android 原生 `TtsPlugin.kt`、iOS 原生 `TtsPlugin.swift`）。
///
/// 没有原生实现（测试、桌面）时 [available] 返回 false，UI 退回提示，
/// 不订阅事件通道。方法通道 `com.itsupergod.xingli/tts`，事件通道
/// `com.itsupergod.xingli/tts/events` 输出 `{state, message}`。
class BroadcastTts {
  BroadcastTts._();

  static final instance = BroadcastTts._();

  static const MethodChannel _methods = MethodChannel(
    'com.itsupergod.xingli/tts',
  );
  static const EventChannel _events = EventChannel(
    'com.itsupergod.xingli/tts/events',
  );

  Stream<BroadcastTtsEvent>? _stream;

  bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// 本机是否可用；不可用时调用方给出「当前设备不支持播报」的提示。
  Future<bool> available() async {
    if (!supported) return false;
    try {
      return await _methods.invokeMethod<bool>('available') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// 事件流只订阅一次；原生实现缺失时不会进入这里。
  Stream<BroadcastTtsEvent> get events =>
      _stream ??= _events.receiveBroadcastStream().map((raw) {
        if (raw is! Map) {
          return const BroadcastTtsEvent(BroadcastTtsEventType.error);
        }
        final state = '${raw['state'] ?? ''}';
        final message = '${raw['message'] ?? ''}';
        return BroadcastTtsEvent(switch (state) {
          'start' => BroadcastTtsEventType.start,
          'done' => BroadcastTtsEventType.done,
          'stopped' => BroadcastTtsEventType.stopped,
          'unavailable' => BroadcastTtsEventType.unavailable,
          _ => BroadcastTtsEventType.error,
        }, message: message);
      });

  /// 朗读 [text]；[rate] 为 0.5–2.0 的语速倍率。
  Future<void> speak(String text, {double rate = 1.0}) async {
    if (!supported) throw const BroadcastTtsException('当前设备不支持系统语音播报');
    try {
      await _methods.invokeMethod<void>('speak', {
        'text': text,
        'rate': rate.clamp(0.5, 2.0),
      });
    } on PlatformException catch (error) {
      throw BroadcastTtsException(error.message ?? '语音播报启动失败');
    } on MissingPluginException {
      throw const BroadcastTtsException('当前设备不支持系统语音播报');
    }
  }

  Future<void> stop() async {
    if (!supported) return;
    try {
      await _methods.invokeMethod<void>('stop');
    } on PlatformException {
      // 停止失败不影响界面回到空闲状态。
    } on MissingPluginException {
      // 同上。
    }
  }
}

/// 播报失败；[message] 可直接展示。
class BroadcastTtsException implements Exception {
  const BroadcastTtsException(this.message);

  final String message;

  @override
  String toString() => message;
}
