import Flutter
import Network
import UIKit
import WebKit

/// 读取构建时生成的第三方原生组件许可证清单。
final class NativeLicensesPlugin: NSObject {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "com.itsupergod.xingli/native_licenses",
      binaryMessenger: messenger
    )
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "read" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(self?.readLicenses())
    }
  }

  private func readLicenses() -> String? {
    if let path = Bundle.main.path(forResource: "native_licenses", ofType: "txt"),
       let text = try? String(contentsOfFile: path, encoding: .utf8) {
      return text
    }
    let bundle = Bundle.main.bundlePath
    let candidates = [
      "\(bundle)/Frameworks/App.framework/flutter_assets/assets/native_licenses.txt",
      "\(bundle)/flutter_assets/assets/native_licenses.txt",
    ]
    for path in candidates {
      if let text = try? String(contentsOfFile: path, encoding: .utf8) {
        return text
      }
    }
    return nil
  }
}

/// iOS 不允许应用内安装 IPA，保留更新通道并返回失败让 Dart 走分享引导。
final class AppUpdatePlugin: NSObject {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "com.itsupergod.xingli/app_update",
      binaryMessenger: messenger
    )
    super.init()
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "installApk":
        let args = call.arguments as? [String: Any]
        let path = args?["path"] as? String
        if let path, !path.isEmpty, FileManager.default.fileExists(atPath: path) {
          result("failed")
        } else {
          result("missing_file")
        }
      case "openInstallPermissionSettings":
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// 通过 iOS 17+ 的 WKWebsiteDataStore 代理配置让 WebView 走本机 SOCKS5 端口。
final class WebProxyPlugin: NSObject {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "com.itsupergod.xingli/web_proxy",
      binaryMessenger: messenger
    )
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call: call, result: result)
    }
  }

  private func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported":
      if #available(iOS 17.0, *) {
        result(true)
      } else {
        result(false)
      }
    case "setOverride":
      let args = call.arguments as? [String: Any]
      guard let port = args?["port"] as? Int, (1...65535).contains(port) else {
        result(FlutterError(code: "arguments", message: "WebView 代理端口无效", details: nil))
        return
      }
      guard #available(iOS 17.0, *) else {
        result(FlutterError(code: "unsupported", message: "系统 WebView 不支持代理覆盖", details: nil))
        return
      }
      guard let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
        result(FlutterError(code: "arguments", message: "WebView 代理端口无效", details: nil))
        return
      }
      let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host("127.0.0.1"), port: nwPort)
      WKWebsiteDataStore.default().proxyConfigurations = [
        ProxyConfiguration(socksv5Proxy: endpoint)
      ]
      result(nil)
    case "clearOverride":
      if #available(iOS 17.0, *) {
        WKWebsiteDataStore.default().proxyConfigurations = []
        result(nil)
      } else {
        result(nil)
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

/// 内置图标 id 与 iOS 备用图标资源名的映射。
enum XingliAppIcons {
  static let defaultId = "default"
  static let ids = ["default", "alt", "mascot", "mascot_color"]
  static let alternateNames: [String: String] = [
    "alt": "AppIconAlt",
    "mascot": "AppIconMascot",
    "mascot_color": "AppIconMascotColor",
  ]

  static func builtinId(for alternateName: String?) -> String {
    guard let alternateName else { return defaultId }
    for (id, name) in alternateNames where name == alternateName {
      return id
    }
    return defaultId
  }
}

/// iOS 仅支持切换内置备用图标；自定义桌面快捷方式不具备系统能力。
final class AppIconPlugin: NSObject {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "com.itsupergod.xingli/app_icon",
      binaryMessenger: messenger
    )
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call: call, result: result)
    }
  }

  private func state() -> [String: Any] {
    let application = UIApplication.shared
    let alternate = application.alternateIconName
    return [
      "supported": application.supportsAlternateIcons,
      "builtinId": XingliAppIcons.builtinId(for: alternate),
      "canPin": false,
      "customPinned": false,
      "pending": false,
    ]
  }

  private func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getState":
      result(state())
    case "setBuiltin":
      let args = call.arguments as? [String: Any]
      guard let id = args?["id"] as? String, XingliAppIcons.ids.contains(id) else {
        result(FlutterError(code: "arguments", message: "未知的应用图标", details: nil))
        return
      }
      guard UIApplication.shared.supportsAlternateIcons else {
        result(FlutterError(code: "unsupported", message: "当前系统不支持切换应用图标", details: nil))
        return
      }
      let target = XingliAppIcons.alternateNames[id]
      if UIApplication.shared.alternateIconName == target {
        result(state())
        return
      }
      DispatchQueue.main.async {
        UIApplication.shared.setAlternateIconName(target) { error in
          DispatchQueue.main.async {
            if let error {
              result(FlutterError(
                code: "icon_failed",
                message: "图标切换失败，请稍后重试",
                details: error.localizedDescription
              ))
            } else {
              result(self.state())
            }
          }
        }
      }
    case "pickImage", "setCustomIcon", "pinCustomIcon":
      result(FlutterError(
        code: "shortcut_unsupported",
        message: "当前系统不支持自定义图标快捷方式",
        details: nil
      ))
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

/// 原生后台诊断队列：最多保留 64 条、7 天，字段在入库前脱敏。
final class NativeDiagnosticsStore {
  static let shared = NativeDiagnosticsStore()

  private let defaultsKey = "xingli.native_diagnostics"
  private let maxRecords = 64
  private let retentionMs: Double = 7 * 24 * 60 * 60 * 1000
  private let lock = NSLock()

  private func load() -> [[String: Any]] {
    guard let data = UserDefaults.standard.data(forKey: defaultsKey),
          let object = try? JSONSerialization.jsonObject(with: data),
          let value = object as? [[String: Any]] else {
      return []
    }
    return value.filter {
      ($0["id"] as? String)?.isEmpty == false && ($0["ts"] as? NSNumber) != nil
    }
  }

  private func save(_ records: [[String: Any]]) -> Bool {
    guard let data = try? JSONSerialization.data(withJSONObject: records) else { return false }
    UserDefaults.standard.set(data, forKey: defaultsKey)
    return true
  }

  private func clean(_ raw: String) -> String {
    var text = raw
    let replacements: [(String, String)] = [
      (#"(?i)(?:https?|content|file)://[^\s<>]+"#, "[REDACTED_URL]"),
      (#"(?i)((?:authorization|cookie|token|password|secret|ticket|jwt|pin|private[_-]?key)\s*[:=]\s*)[^\r\n]+"#, "$1[REDACTED_SECRET]"),
      (#"(?i)((?:student[_-]?id|studentnumber|payload)\s*[:=]\s*)[^\r\n]+"#, "$1[REDACTED_PERSONAL]"),
      (#"(?<!\d)\d{12,}(?!\d)"#, "[REDACTED_ID]"),
      (#"/(?:data|storage|sdcard|var|private)/[^\s:]+"#, "[REDACTED_PATH]"),
    ]
    for (pattern, template) in replacements {
      text = text.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
    }
    return text
  }

  private func safeDetails(_ details: [String: Any]) -> [String: Any] {
    var result: [String: Any] = [:]
    for key in ["stage", "reason_code"] {
      if let text = details[key] as? String,
         text.range(of: "^[a-zA-Z0-9_.]+$", options: .regularExpression) != nil {
        result[key] = text
      }
    }
    if let message = details["message"] as? String {
      let cleaned = clean(message)
      result["message"] = cleaned
      if cleaned != message { result["message_redacted"] = true }
    }
    if let type = details["native_type"] as? String,
       type.range(of: "^[a-zA-Z0-9_.$]+$", options: .regularExpression) != nil {
      result["native_type"] = type
    }
    if let stack = details["stack"] as? String {
      result["stack"] = clean(stack)
    }
    result["capture_source"] = "ios_background"
    return result
  }

  func enqueue(scope: String, event: String?, details: [String: Any]) {
    lock.lock()
    defer { lock.unlock() }
    let now = Double(Date().timeIntervalSince1970 * 1000)
    var records = load().filter {
      let ts = ($0["ts"] as? NSNumber)?.doubleValue ?? 0
      return now - ts <= retentionMs
    }
    let reason = details["reason_code"] as? String ?? ""
    let fallback = reason.contains("unavailable") || reason.contains("permission")
      || reason.contains("revoked") || details["degraded"] as? Bool == true
    let record: [String: Any] = [
      "id": UUID().uuidString,
      "ts": Int(now),
      "scope": scope,
      "event": event ?? (fallback ? "background.degraded" : "background.failed"),
      "details": safeDetails(details),
    ]
    records.append(record)
    if records.count > maxRecords {
      let dropped = records.count - maxRecords
      let previous = ((records.first?["details"] as? [String: Any])?["queue_dropped_before"] as? Int) ?? 0
      records.removeFirst(dropped)
      if var details = records.last?["details"] as? [String: Any],
         var latest = records.last {
        details["queue_dropped_before"] = dropped + previous
        latest["details"] = details
        records[records.count - 1] = latest
      }
    }
    _ = save(records)
  }

  func read() -> [[String: Any]] {
    lock.lock()
    defer { lock.unlock() }
    let now = Double(Date().timeIntervalSince1970 * 1000)
    let records = load()
    let retained = records.filter {
      let ts = ($0["ts"] as? NSNumber)?.doubleValue ?? 0
      return now - ts <= retentionMs
    }
    if retained.count != records.count { _ = save(retained) }
    return retained
  }

  func acknowledge(_ ids: Set<String>) {
    lock.lock()
    defer { lock.unlock() }
    let now = Double(Date().timeIntervalSince1970 * 1000)
    let retained = load().filter {
      let ts = ($0["ts"] as? NSNumber)?.doubleValue ?? 0
      return now - ts <= retentionMs && !ids.contains(($0["id"] as? String) ?? "")
    }
    _ = save(retained)
  }

  func clear() -> Bool {
    lock.lock()
    defer { lock.unlock() }
    UserDefaults.standard.removeObject(forKey: defaultsKey)
    return load().isEmpty
  }
}

/// 诊断日志通道：控制台写入与原生后台诊断队列读取/确认/清除。
final class DiagnosticLoggingPlugin: NSObject {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "com.itsupergod.xingli/diagnostic_logging",
      binaryMessenger: messenger
    )
    super.init()
    channel.setMethodCallHandler { call, result in
      self.handle(call: call, result: result)
    }
  }

  private func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "write":
      guard let args = call.arguments as? [String: Any],
            let level = args["level"] as? Int,
            let message = args["message"] as? String else {
        result(FlutterError(code: "arguments", message: "日志参数无效", details: nil))
        return
      }
      let name: String
      switch level {
      case 0: name = "DEBUG"
      case 1: name = "INFO"
      case 2: name = "WARN"
      default: name = "ERROR"
      }
      NSLog("[Xingli][%@] %@", name, message)
      result(nil)
    case "readNativeDiagnostics":
      result(NativeDiagnosticsStore.shared.read())
    case "acknowledgeNativeDiagnostics":
      let ids = Set((call.arguments as? [String: Any])?["ids"] as? [String] ?? [])
      NativeDiagnosticsStore.shared.acknowledge(ids)
      result(nil)
    case "clearNativeDiagnostics":
      if NativeDiagnosticsStore.shared.clear() {
        result(nil)
      } else {
        result(FlutterError(code: "native_diagnostics_unavailable", message: "原生诊断队列暂不可用", details: nil))
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
