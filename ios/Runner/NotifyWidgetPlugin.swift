import Flutter
import UIKit
import UserNotifications

/// 通知点击的统一入口：通知中心在前台展示，并把点击路由交给 Flutter。
final class XingliNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
  static let shared = XingliNotificationDelegate()
  weak var plugin: NotifyWidgetPlugin?

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler:
      @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .sound, .list])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
      let request = response.notification.request
      let route = (request.content.userInfo["route"] as? String)
        ?? Self.defaultRoute(for: request.identifier)
      DispatchQueue.main.async { [weak self] in
        if let plugin = self?.plugin {
          plugin.deliverRoute(route)
        } else {
          UserDefaults.standard.set(route, forKey: NotifyWidgetPlugin.pendingRouteKey)
        }
      }
    }
    completionHandler()
  }

  private static func defaultRoute(for identifier: String) -> String {
    if identifier.hasPrefix("xingli.nextday.") {
      return "/apps/timetable?focus=tomorrow"
    }
    return "/apps/timetable"
  }
}

/// 课表提醒与桌面小组件通道 `com.itsupergod.xingli/notify_widget`。
///
/// iOS 使用 `UNUserNotificationCenter` 本地通知；桌面小组件暂不可用，
/// 添加请求统一返回手动指引，由 Dart 页面展示系统操作步骤。
final class NotifyWidgetPlugin: NSObject {
  static let pendingRouteKey = "xingli.notify.pending_route"
  private let widgetPayloadKey = "xingli.notify.widget_payload"
  private let classAlarmsKey = "xingli.notify.class_alarms"

  private let channel: FlutterMethodChannel
  private let defaults = UserDefaults.standard
  private let workQueue = DispatchQueue(
    label: "com.itsupergod.xingli.notify-widget",
    qos: .userInitiated
  )
  private var permissionRequestInFlight = false

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "com.itsupergod.xingli/notify_widget",
      binaryMessenger: messenger
    )
    super.init()
    UNUserNotificationCenter.current().delegate = XingliNotificationDelegate.shared
    XingliNotificationDelegate.shared.plugin = self
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call: call, result: result)
    }
  }

  /// 把通知 / 小组件点击路由交给 Dart；冷启动期间暂存等待 `takeLaunchRoute` 取走。
  func deliverRoute(_ route: String) {
    if UIApplication.shared.applicationState == .active {
      defaults.removeObject(forKey: Self.pendingRouteKey)
      channel.invokeMethod("openRoute", arguments: route)
      return
    }
    defaults.set(route, forKey: Self.pendingRouteKey)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
      guard let self else { return }
      guard self.defaults.string(forKey: Self.pendingRouteKey) == route else {
        return
      }
      self.defaults.removeObject(forKey: Self.pendingRouteKey)
      self.channel.invokeMethod("openRoute", arguments: route)
    }
  }

  private func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "scheduleReminders":
      let json = (call.arguments as? [String: Any])?["alarms"] as? String ?? "[]"
      workQueue.async {
        self.scheduleClassReminders(json: json) { value in
          DispatchQueue.main.async { result(value) }
        }
      }
    case "cancelReminders":
      cancelClassReminders { value in
        DispatchQueue.main.async { result(value) }
      }
    case "updateWidget":
      let json = (call.arguments as? [String: Any])?["payload"] as? String ?? ""
      defaults.set(json, forKey: widgetPayloadKey)
      result(nil)
    case "permissionStatus":
      permissionStatus(result: result)
    case "requestNotificationPermission":
      requestNotificationPermission(result: result)
    case "openExactAlarmSettings", "openBatteryOptimizationSettings",
         "openWidgetShortcutSettings":
      result(false)
    case "openNotificationSettings":
      openNotificationSettings(result: result)
    case "pinWidget":
      result("manual")
    case "takeLaunchRoute":
      let route = defaults.string(forKey: Self.pendingRouteKey)
      defaults.removeObject(forKey: Self.pendingRouteKey)
      result(route)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func permissionStatus(result: @escaping FlutterResult) {
    UNUserNotificationCenter.current().getNotificationSettings { settings in
      let granted: Bool
      switch settings.authorizationStatus {
      case .authorized, .provisional, .ephemeral:
        granted = true
      default:
        granted = false
      }
      DispatchQueue.main.async {
        result([
          "notifications": granted,
          "exactAlarm": true,
          "ignoringBattery": true,
        ])
      }
    }
  }

  private func requestNotificationPermission(result: @escaping FlutterResult) {
    if permissionRequestInFlight {
      result(false)
      return
    }
    permissionRequestInFlight = true
    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings { [weak self] settings in
      guard let self else { return }
      DispatchQueue.main.async {
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
          self.permissionRequestInFlight = false
          result(true)
        case .denied:
          self.permissionRequestInFlight = false
          result(false)
        default:
          center.requestAuthorization(options: [.alert, .sound, .badge]) {
            granted,
            _ in
            DispatchQueue.main.async {
              self.permissionRequestInFlight = false
              if granted {
                NextDayReminderCenter.shared.reschedule()
              }
              result(granted)
            }
          }
        }
      }
    }
  }

  private func openNotificationSettings(result: @escaping FlutterResult) {
    guard let url = URL(string: UIApplication.openSettingsURLString) else {
      result(false)
      return
    }
    DispatchQueue.main.async {
      UIApplication.shared.open(url, options: [:]) { success in
        DispatchQueue.main.async { result(success) }
      }
    }
  }

  private func cancelClassReminders(completion: @escaping ([String: Any]) -> Void) {
    defaults.set("[]", forKey: classAlarmsKey)
    let center = UNUserNotificationCenter.current()
    center.getPendingNotificationRequests { requests in
      let ids = requests.map { $0.identifier }.filter {
        $0.hasPrefix("xingli.class.")
      }
      center.removePendingNotificationRequests(withIdentifiers: ids)
      completion([
        "scheduled_count": 0,
        "exact": true,
        "diagnostics": [],
      ])
    }
  }

  private func scheduleClassReminders(
    json: String,
    completion: @escaping ([String: Any]) -> Void
  ) {
    defaults.set(json, forKey: classAlarmsKey)
    let lock = NSLock()
    var diagnostics: [[String: Any]] = []
    var alarms: [[String: Any]] = []
    if let data = json.data(using: .utf8),
       let object = try? JSONSerialization.jsonObject(with: data),
       let array = object as? [Any] {
      alarms = array.compactMap { $0 as? [String: Any] }
    } else if !json.isEmpty {
      diagnostics.append([
        "reason_code": "alarm_cache_invalid_json",
        "stage": "reminder.decode",
      ])
    }
    let now = Date()
    let center = UNUserNotificationCenter.current()
    center.getPendingNotificationRequests { [weak self] requests in
      guard let self else {
        completion(["scheduled_count": 0, "exact": true, "diagnostics": []])
        return
      }
      let oldIds = requests.map { $0.identifier }.filter {
        $0.hasPrefix("xingli.class.")
      }
      center.removePendingNotificationRequests(withIdentifiers: oldIds)
      var scheduled = 0
      var index = 0
      let group = DispatchGroup()
      for alarm in alarms {
        guard let fireAtText = alarm["fireAt"] as? String,
              let classStartText = alarm["classStart"] as? String,
              let fireAt = XingliNotifyTime.parseWall(fireAtText),
              let classStart = XingliNotifyTime.parseWall(classStartText),
              fireAt > now,
              classStart > now else {
          continue
        }
        let title = (alarm["title"] as? String) ?? ""
        let body = (alarm["body"] as? String) ?? ""
        let content = UNMutableNotificationContent()
        content.title = title.isEmpty ? "即将上课" : title
        content.body = body
        content.sound = .default
        content.threadIdentifier = "class_reminder"
        content.userInfo = ["route": "/apps/timetable"]
        let components = Calendar.current.dateComponents(
          [.year, .month, .day, .hour, .minute],
          from: fireAt
        )
        let trigger = UNCalendarNotificationTrigger(
          dateMatching: components,
          repeats: false
        )
        let request = UNNotificationRequest(
          identifier: "xingli.class.\(index)",
          content: content,
          trigger: trigger
        )
        index += 1
        group.enter()
        center.add(request) { error in
          lock.lock()
          if error == nil {
            scheduled += 1
          } else {
            diagnostics.append([
              "reason_code": "alarm_schedule_failed",
              "stage": "reminder.schedule",
            ])
          }
          lock.unlock()
          group.leave()
        }
      }
      group.notify(queue: self.workQueue) {
        lock.lock()
        let resultDiagnostics = diagnostics
        let count = scheduled
        lock.unlock()
        completion([
          "scheduled_count": count,
          "exact": true,
          "diagnostics": resultDiagnostics,
        ])
      }
    }
  }
}
