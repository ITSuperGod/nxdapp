import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 一次语音识别事件。
class CalendarSpeechEvent {
  const CalendarSpeechEvent({required this.type, this.text = ''});

  /// `partial` 临时结果 / `final` 最终结果 / `error` 失败。
  final String type;
  final String text;
}

/// 语音输入桥（Android 系统 SpeechRecognizer 与 iOS Speech 框架，见
/// `SpeechPlugin.kt` / `SpeechPlugin.swift`）。
///
/// 没有原生实现（测试、桌面）时 [available] 返回 false，调用方退化成
/// 纯文字输入，不做任何提示升级。
class CalendarVoice {
  CalendarVoice._();

  static final instance = CalendarVoice._();

  static const MethodChannel _methods = MethodChannel(
    'com.itsupergod.xingli/speech',
  );
  static const EventChannel _events = EventChannel(
    'com.itsupergod.xingli/speech/events',
  );

  Stream<CalendarSpeechEvent>? _stream;

  bool get _supportedPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// 当前平台是否有可用的语音识别。
  Future<bool> available() async {
    if (!_supportedPlatform) return false;
    try {
      return await _methods.invokeMethod<bool>('available') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// 申请麦克风权限；已有权限时直接返回 true。
  Future<bool> requestPermission() async {
    if (!_supportedPlatform) return false;
    try {
      return await _methods.invokeMethod<bool>('requestPermission') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// 开始聆听；失败抛 [PlatformException]。
  Future<void> start() async {
    if (!_supportedPlatform) return;
    await _methods.invokeMethod<void>('start');
  }

  /// 停止并等待最终结果。
  Future<void> stop() async {
    if (!_supportedPlatform) return;
    await _methods.invokeMethod<void>('stop');
  }

  /// 放弃本次识别。
  Future<void> cancel() async {
    if (!_supportedPlatform) return;
    try {
      await _methods.invokeMethod<void>('cancel');
    } on PlatformException {
      // 取消失败不影响用户回到文字输入。
    } on MissingPluginException {
      // 没有原生实现时忽略。
    }
  }

  /// 识别事件流；同一实例复用一条订阅。
  Stream<CalendarSpeechEvent> get events {
    final existing = _stream;
    if (existing != null) return existing;
    late final StreamController<CalendarSpeechEvent> controller;
    controller = StreamController<CalendarSpeechEvent>.broadcast(
      onListen: () {
        _subscription ??= _events.receiveBroadcastStream().listen(
          (event) {
            if (!controller.isClosed && event is Map) {
              controller.add(
                CalendarSpeechEvent(
                  type: '${event['type'] ?? ''}',
                  text: '${event['text'] ?? ''}',
                ),
              );
            }
          },
          onError: (Object _) {
            if (!controller.isClosed) {
              controller.add(const CalendarSpeechEvent(type: 'error'));
            }
          },
        );
      },
      onCancel: () {
        _subscription?.cancel();
        _subscription = null;
      },
    );
    _stream = controller.stream;
    return _stream!;
  }

  StreamSubscription<dynamic>? _subscription;

  /// 测试用：重置事件流。
  @visibleForTesting
  void resetForTesting() {
    _subscription?.cancel();
    _subscription = null;
    _stream = null;
  }
}
