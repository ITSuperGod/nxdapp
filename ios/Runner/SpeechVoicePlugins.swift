import AVFoundation
import Flutter
import Speech
import UIKit

/// 系统语音合成：使用 AVSpeechSynthesizer，按句末标点切分长文本后排队播报。
final class TtsPlugin: NSObject, FlutterStreamHandler, AVSpeechSynthesizerDelegate {
  private let methodChannel: FlutterMethodChannel
  private let eventChannel: FlutterEventChannel
  private var eventSink: FlutterEventSink?
  private let synthesizer = AVSpeechSynthesizer()
  private var utterances: [ObjectIdentifier: Int] = [:]
  private var lastUtterance: AVSpeechUtterance?
  private var started = false

  init(messenger: FlutterBinaryMessenger) {
    methodChannel = FlutterMethodChannel(
      name: "com.itsupergod.xingli/tts",
      binaryMessenger: messenger
    )
    eventChannel = FlutterEventChannel(
      name: "com.itsupergod.xingli/tts/events",
      binaryMessenger: messenger
    )
    super.init()
    synthesizer.delegate = self
    eventChannel.setStreamHandler(self)
    methodChannel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call: call, result: result)
    }
  }

  private func hasChineseVoice() -> Bool {
    if AVSpeechSynthesisVoice(language: "zh-CN") != nil { return true }
    return AVSpeechSynthesisVoice.speechVoices().contains {
      let language = $0.language.lowercased()
      return language.hasPrefix("zh") || language.hasPrefix("cmn")
    }
  }

  private func preferredChineseVoice() -> AVSpeechSynthesisVoice? {
    let voices = AVSpeechSynthesisVoice.speechVoices().filter {
      let language = $0.language.lowercased()
      return language.hasPrefix("zh") || language.hasPrefix("cmn")
    }
    if let female = voices.first(where: { $0.name.lowercased().contains("female") }) {
      return female
    }
    return AVSpeechSynthesisVoice(language: "zh-CN") ?? voices.first
  }

  private func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "available":
      result(hasChineseVoice())
    case "speak":
      let args = call.arguments as? [String: Any]
      let text = (args?["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let rate = (args?["rate"] as? NSNumber)?.floatValue ?? 1.0
      guard !text.isEmpty else {
        result(FlutterError(code: "arguments", message: "没有可播报的内容", details: nil))
        return
      }
      guard hasChineseVoice() else {
        emit("unavailable", "系统未安装中文语音")
        result(FlutterError(code: "unavailable", message: "系统语音服务不可用", details: nil))
        return
      }
      speak(text: text, rate: rate)
      result(nil)
    case "stop":
      lastUtterance = nil
      utterances.removeAll()
      if synthesizer.isSpeaking || synthesizer.isPaused {
        synthesizer.stopSpeaking(at: .immediate)
      }
      emit("stopped", nil)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func speak(text: String, rate: Float) {
    if synthesizer.isSpeaking || synthesizer.isPaused {
      lastUtterance = nil
      utterances.removeAll()
      synthesizer.stopSpeaking(at: .immediate)
    }
    let session = AVAudioSession.sharedInstance()
    try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
    try? session.setActive(true)
    let chunks = splitText(text, limit: 400)
    guard !chunks.isEmpty else { return }
    let speed = min(max(rate * AVSpeechUtteranceDefaultSpeechRate, 0.1), 1.0)
    let voice = preferredChineseVoice()
    started = false
    for (index, chunk) in chunks.enumerated() {
      let utterance = AVSpeechUtterance(string: chunk)
      utterance.voice = voice
      utterance.rate = speed
      utterance.volume = 1.0
      utterances[ObjectIdentifier(utterance)] = index
      if index == chunks.count - 1 { lastUtterance = utterance }
      synthesizer.speak(utterance)
    }
  }

  /// 按句末标点切分长文本，避免单次合成超过引擎上限。
  private func splitText(_ text: String, limit: Int) -> [String] {
    let characters = Array(text)
    if characters.count <= limit { return [text] }
    let punctuation: Set<Character> = ["。", "！", "？", "；", "\n", ".", "!", "?", ";"]
    var chunks: [String] = []
    var start = 0
    while start < characters.count {
      var end = min(start + limit, characters.count)
      if end < characters.count {
        var index = end - 1
        let floor = start + limit / 2
        while index >= floor {
          if punctuation.contains(characters[index]) {
            end = index + 1
            break
          }
          index -= 1
        }
      }
      chunks.append(String(characters[start..<end]))
      start = end
    }
    return chunks
  }

  private func emit(_ state: String, _ message: String?) {
    var payload: [String: Any] = ["state": state]
    if let message { payload["message"] = message }
    DispatchQueue.main.async { [weak self] in
      self?.eventSink?(payload)
    }
  }

  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
    if !started {
      started = true
      emit("start", nil)
    }
  }

  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    utterances.removeValue(forKey: ObjectIdentifier(utterance))
    if let last = lastUtterance, last === utterance {
      lastUtterance = nil
      emit("done", nil)
    }
  }

  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
    utterances.removeValue(forKey: ObjectIdentifier(utterance))
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }
}

/// 系统语音识别：使用 SFSpeechRecognizer 与 AVAudioEngine，实时上报中间与最终结果。
final class SpeechPlugin: NSObject, FlutterStreamHandler {
  private let methodChannel: FlutterMethodChannel
  private let eventChannel: FlutterEventChannel
  private var eventSink: FlutterEventSink?
  private let audioEngine = AVAudioEngine()
  private var recognizer: SFSpeechRecognizer?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private var listening = false
  private var stopRequested = false
  private var finished = true
  private var tapInstalled = false
  private var generation = 0

  init(messenger: FlutterBinaryMessenger) {
    methodChannel = FlutterMethodChannel(
      name: "com.itsupergod.xingli/speech",
      binaryMessenger: messenger
    )
    eventChannel = FlutterEventChannel(
      name: "com.itsupergod.xingli/speech/events",
      binaryMessenger: messenger
    )
    super.init()
    eventChannel.setStreamHandler(self)
    methodChannel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call: call, result: result)
    }
  }

  private func currentRecognizer() -> SFSpeechRecognizer? {
    if recognizer == nil {
      recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    }
    return recognizer
  }

  private func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "available":
      result(currentRecognizer()?.isAvailable ?? false)
    case "requestPermission":
      requestPermissions(result: result)
    case "start":
      startRecognition(result: result)
    case "stop":
      stopRecognition()
      result(nil)
    case "cancel":
      releaseSession()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func requestPermissions(result: @escaping FlutterResult) {
    let speechStatus = SFSpeechRecognizer.authorizationStatus()
    if speechStatus == .denied || speechStatus == .restricted {
      result(false)
      return
    }
    let askMic = {
      let session = AVAudioSession.sharedInstance()
      switch session.recordPermission {
      case .granted:
        result(true)
      case .denied:
        result(false)
      case .undetermined:
        session.requestRecordPermission { granted in
          DispatchQueue.main.async { result(granted) }
        }
      @unknown default:
        result(false)
      }
    }
    if speechStatus == .authorized {
      askMic()
    } else {
      SFSpeechRecognizer.requestAuthorization { status in
        DispatchQueue.main.async {
          if status == .authorized {
            askMic()
          } else {
            result(false)
          }
        }
      }
    }
  }

  private func startRecognition(result: @escaping FlutterResult) {
    guard let recognizer = currentRecognizer(), recognizer.isAvailable else {
      result(FlutterError(code: "unavailable", message: "本机没有可用的语音识别服务", details: nil))
      return
    }
    guard AVAudioSession.sharedInstance().recordPermission == .granted else {
      result(FlutterError(code: "permission_denied", message: "没有麦克风权限", details: nil))
      return
    }
    guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
      result(FlutterError(code: "permission_denied", message: "没有麦克风权限", details: nil))
      return
    }
    releaseSession()
    generation += 1
    let currentGeneration = generation
    finished = false
    stopRequested = false
    listening = true
    let newRequest = SFSpeechAudioBufferRecognitionRequest()
    newRequest.shouldReportPartialResults = true
    newRequest.taskHint = .dictation
    request = newRequest
    let createdTask = recognizer.recognitionTask(with: newRequest) { [weak self] recognitionResult, error in
      DispatchQueue.main.async {
        self?.handleTaskResult(
          generation: currentGeneration,
          result: recognitionResult,
          error: error
        )
      }
    }
    task = createdTask
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.record, mode: .measurement, options: [.duckOthers, .allowBluetooth])
      try session.setActive(true)
      let input = audioEngine.inputNode
      let format = input.outputFormat(forBus: 0)
      guard format.sampleRate > 0, format.channelCount > 0 else {
        throw NSError(domain: "xingli.speech", code: 1, userInfo: nil)
      }
      if tapInstalled {
        input.removeTap(onBus: 0)
        tapInstalled = false
      }
      input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
        newRequest.append(buffer)
      }
      tapInstalled = true
      audioEngine.prepare()
      try audioEngine.start()
      result(nil)
    } catch {
      releaseSession()
      result(FlutterError(
        code: "start_failed",
        message: "无法启动语音识别",
        details: error.localizedDescription
      ))
    }
  }

  private func stopRecognition() {
    guard listening else { return }
    stopRequested = true
    listening = false
    stopAudio()
    request?.endAudio()
  }

  private func stopAudio() {
    if audioEngine.isRunning {
      audioEngine.stop()
    }
    if tapInstalled {
      audioEngine.inputNode.removeTap(onBus: 0)
      tapInstalled = false
    }
  }

  private func releaseSession() {
    generation += 1
    listening = false
    stopRequested = false
    finished = true
    stopAudio()
    task?.cancel()
    task = nil
    request = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
  }

  private func handleTaskResult(
    generation callbackGeneration: Int,
    result: SFSpeechRecognitionResult?,
    error: Error?
  ) {
    guard callbackGeneration == generation, !finished else { return }
    if let result {
      let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
      if result.isFinal {
        finished = true
        if text.isEmpty {
          emit("error", "没有识别到语音内容")
        } else {
          emit("final", text)
        }
        finishRecognition()
        return
      }
      if !text.isEmpty {
        emit("partial", text)
      }
      return
    }
    if let error {
      finished = true
      let message: String
      if stopRequested {
        message = "语音识别未完成"
      } else {
        message = mapError(error)
      }
      emit("error", message)
      finishRecognition()
    }
  }

  private func finishRecognition() {
    listening = false
    stopAudio()
    task = nil
    request = nil
    try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
  }

  private func mapError(_ error: Error) -> String {
    let nsError = error as NSError
    if nsError.domain == NSURLErrorDomain {
      return "网络异常，语音识别不可用"
    }
    switch nsError.code {
    case 1101, 1100:
      return "录音出错，请重试"
    case 1107:
      return "语音识别正忙，请稍后重试"
    case 1110:
      return "没有检测到说话声"
    case 203:
      return "没有听清，请再说一次"
    case 216:
      return "语音识别已停止"
    case 1700, 301:
      return "网络异常，语音识别不可用"
    default:
      return "语音识别服务暂不可用"
    }
  }

  private func emit(_ type: String, _ text: String) {
    DispatchQueue.main.async { [weak self] in
      self?.eventSink?(["type": type, "text": text])
    }
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    releaseSession()
    return nil
  }
}
