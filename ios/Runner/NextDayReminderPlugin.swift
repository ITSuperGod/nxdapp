import Flutter
import UIKit
import UserNotifications

/// 课表提醒共用的本地墙上时间解析与格式化工具。
enum XingliNotifyTime {
  private static func wallFormatter() -> DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = TimeZone.current
    formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
    formatter.isLenient = false
    return formatter
  }

  private static func dayFormatter() -> DateFormatter {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = TimeZone.current
    formatter.dateFormat = "yyyy-MM-dd"
    formatter.isLenient = false
    return formatter
  }

  /// 解析本地墙上时间 `yyyy-MM-dd'T'HH:mm`，按当前时区换算。
  static func parseWall(_ value: String) -> Date? {
    guard !value.isEmpty else { return nil }
    return wallFormatter().date(from: value)
  }

  /// 解析本地自然日 `yyyy-MM-dd`，返回当天零点。
  static func parseDay(_ value: String) -> Date? {
    guard !value.isEmpty else { return nil }
    return dayFormatter().date(from: value)
  }

  /// 把时间格式化为本地自然日 `yyyy-MM-dd`。
  static func dayString(_ date: Date) -> String {
    dayFormatter().string(from: date)
  }
}

/// 原生提醒通道返回给 Dart 的错误。
struct XingliChannelError: Error {
  let code: String
  let message: String
}

/// 明日课表提醒的本机持久化与本地通知调度。
///
/// 关闭或解绑时立即清空 payload 并取消已投递通知；当天去重标记独立保留，
/// 反复切换开关或改时间不会在当天重复提醒。
final class NextDayReminderCenter {
  static let shared = NextDayReminderCenter()

  private let defaults = UserDefaults.standard
  private let queue = DispatchQueue(
    label: "com.itsupergod.xingli.next-day-reminder",
    qos: .utility
  )
  private let enabledKey = "xingli.next_day.enabled"
  private let minuteKey = "xingli.next_day.minute"
  private let payloadsKey = "xingli.next_day.payloads"
  private let lastNotifyKey = "xingli.next_day.last_notify_date"
  private let scheduledIdsKey = "xingli.next_day.scheduled_ids"
  private let todayIdentifier = "xingli.nextday.today"
  private let pendingNotificationLimit = 60

  private init() {}

  /// 原子替换全部日期文案并重排明日提醒。
  func update(
    _ args: [String: Any],
    completion: @escaping (Result<[String: Any], XingliChannelError>) -> Void
  ) {
    queue.async {
      let rawMinute = (args["minuteOfDay"] as? NSNumber)?.intValue ?? 1320
      let minute = (1260...1410).contains(rawMinute) && rawMinute % 30 == 0
        ? rawMinute
        : 1320
      let enabled = (args["enabled"] as? Bool) == true
      let payloads: [String: Any] = enabled
        ? (args["payloads"] as? [String: Any] ?? [:])
        : [:]
      guard JSONSerialization.isValidJSONObject(payloads),
            let data = try? JSONSerialization.data(withJSONObject: payloads),
            let payloadText = String(data: data, encoding: .utf8) else {
        completion(.failure(XingliChannelError(
          code: "storage",
          message: "明日提醒配置保存失败"
        )))
        return
      }
      let defaults = self.defaults
      defaults.set(enabled, forKey: self.enabledKey)
      defaults.set(minute, forKey: self.minuteKey)
      defaults.set(payloadText, forKey: self.payloadsKey)
      let saved = (defaults.object(forKey: self.enabledKey) as? Bool) == enabled
        && (defaults.object(forKey: self.minuteKey) as? Int) == minute
        && (defaults.string(forKey: self.payloadsKey) ?? "") == payloadText
      guard saved else {
        completion(.failure(XingliChannelError(
          code: "storage",
          message: "明日提醒配置保存失败"
        )))
        return
      }
      self.rescheduleLocked { diagnostics in
        completion(.success(["diagnostics": diagnostics]))
      }
    }
  }

  /// 按当前保存的状态重新安排下一次及后续可预知的提醒。
  func reschedule() {
    queue.async {
      self.rescheduleLocked { _ in }
    }
  }

  /// 请求通知权限；首次授权后立即重排，确保当晚即可提醒。
  func requestAuthorization(completion: @escaping (Bool) -> Void) {
    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings { settings in
      switch settings.authorizationStatus {
      case .authorized, .provisional, .ephemeral:
        completion(true)
      case .denied:
        completion(false)
      default:
        center.requestAuthorization(options: [.alert, .sound, .badge]) {
          granted,
          _ in
          if granted {
            self.reschedule()
          }
          completion(granted)
        }
      }
    }
  }

  private func rescheduleLocked(_ completion: @escaping ([[String: Any]]) -> Void) {
    let center = UNUserNotificationCenter.current()
    let defaults = self.defaults
    let enabled = defaults.bool(forKey: enabledKey)
    let minute = defaults.integer(forKey: minuteKey)
    let previousIds = (defaults.stringArray(forKey: scheduledIdsKey) ?? [])
      + [todayIdentifier]
    center.removePendingNotificationRequests(withIdentifiers: previousIds)
    guard enabled else {
      center.removeDeliveredNotifications(withIdentifiers: previousIds)
      defaults.set([String](), forKey: scheduledIdsKey)
      completion([])
      return
    }
    guard let payloadText = defaults.string(forKey: payloadsKey),
          let payloadData = payloadText.data(using: .utf8),
          let parsed = (try? JSONSerialization.jsonObject(with: payloadData))
            as? [String: Any] else {
      defaults.set([String](), forKey: scheduledIdsKey)
      completion([[
        "reason_code": "reminder_cache_invalid_json",
        "stage": "next_day.decode",
      ]])
      return
    }
    let now = Date()
    let todayText = XingliNotifyTime.dayString(now)
    let hour = minute / 60
    let minutePart = minute % 60
    var futureItems: [
      (date: String, fire: Date, title: String, body: String)
    ] = []
    var missedToday: (title: String, body: String)?
    for key in parsed.keys.sorted() {
      guard let payload = parsed[key] as? [String: Any] else { continue }
      guard let day = XingliNotifyTime.parseDay(key) else { continue }
      guard let fire = Calendar.current.date(
        bySettingHour: hour,
        minute: minutePart,
        second: 0,
        of: day
      ) else { continue }
      let title = (payload["title"] as? String) ?? ""
      let bodyText = (payload["body"] as? String) ?? ""
      let warmRaw = payload["warmLine"] as? String
      let warm = (warmRaw == nil || warmRaw == "null") ? "" : (warmRaw ?? "")
      let body = [bodyText, warm].filter { !$0.isEmpty }.joined(separator: "\n")
      if title.isEmpty && body.isEmpty { continue }
      if fire > now {
        futureItems.append(
          (date: key, fire: fire, title: title, body: body)
        )
      } else if key == todayText {
        missedToday = (title: title, body: body)
      }
    }
    var diagnostics: [[String: Any]] = []
    let group = DispatchGroup()
    var notificationsAuthorized = false
    var pendingClassCount = 0
    group.enter()
    center.getNotificationSettings { settings in
      switch settings.authorizationStatus {
      case .authorized, .provisional, .ephemeral:
        notificationsAuthorized = true
      default:
        notificationsAuthorized = false
      }
      group.leave()
    }
    group.enter()
    center.getPendingNotificationRequests { requests in
      pendingClassCount = requests.filter {
        $0.identifier.hasPrefix("xingli.class.")
      }.count
      group.leave()
    }
    group.notify(queue: queue) { [weak self] in
      guard let self else {
        completion([])
        return
      }
      let available = max(0, self.pendingNotificationLimit - pendingClassCount)
      let selected = Array(futureItems.prefix(available))
      var scheduledIds: [String] = []
      for item in selected {
        let identifier = "xingli.nextday.\(item.date)"
        let content = UNMutableNotificationContent()
        content.title = item.title.isEmpty ? "明日课表" : item.title
        content.body = item.body
        content.sound = .default
        content.threadIdentifier = "timetable_next_day"
        content.userInfo = ["route": "/apps/timetable?focus=tomorrow"]
        let components = Calendar.current.dateComponents(
          [.year, .month, .day, .hour, .minute],
          from: item.fire
        )
        let trigger = UNCalendarNotificationTrigger(
          dateMatching: components,
          repeats: false
        )
        let request = UNNotificationRequest(
          identifier: identifier,
          content: content,
          trigger: trigger
        )
        scheduledIds.append(identifier)
        center.add(request) { error in
          if error == nil && item.date == todayText {
            self.defaults.set(todayText, forKey: self.lastNotifyKey)
          }
        }
      }
      self.defaults.set(scheduledIds, forKey: self.scheduledIdsKey)
      guard let missed = missedToday,
            notificationsAuthorized,
            self.defaults.string(forKey: self.lastNotifyKey) != todayText else {
        completion(diagnostics)
        return
      }
      let content = UNMutableNotificationContent()
      content.title = missed.title.isEmpty ? "明日课表" : missed.title
      content.body = missed.body
      content.sound = .default
      content.threadIdentifier = "timetable_next_day"
      content.userInfo = ["route": "/apps/timetable?focus=tomorrow"]
      let request = UNNotificationRequest(
        identifier: self.todayIdentifier,
        content: content,
        trigger: nil
      )
      center.add(request) { error in
        // add 的回调在任意队列执行，切回串行队列后再写诊断并回传结果。
        self.queue.async {
          if error == nil {
            self.defaults.set(todayText, forKey: self.lastNotifyKey)
          } else {
            diagnostics.append([
              "reason_code": "notification_permission_revoked",
              "stage": "next_day.notify",
            ])
          }
          completion(diagnostics)
        }
      }
    }
  }
}

/// 明日提醒原生通道 `com.itsupergod.xingli/timetable_next_day`。
final class NextDayReminderPlugin: NSObject {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "com.itsupergod.xingli/timetable_next_day",
      binaryMessenger: messenger
    )
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call: call, result: result)
    }
  }

  private func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "update":
      guard let args = call.arguments as? [String: Any] else {
        result(FlutterError(
          code: "arguments",
          message: "缺少明日提醒配置",
          details: nil
        ))
        return
      }
      NextDayReminderCenter.shared.update(args) { outcome in
        DispatchQueue.main.async {
          switch outcome {
          case .success(let value):
            result(value)
          case .failure(let error):
            result(FlutterError(
              code: error.code,
              message: error.message,
              details: nil
            ))
          }
        }
      }
    case "requestPermission":
      NextDayReminderCenter.shared.requestAuthorization { granted in
        DispatchQueue.main.async { result(granted) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
