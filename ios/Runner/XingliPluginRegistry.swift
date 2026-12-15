import Flutter
import UIKit

/// 注册「星历」的自定义 Flutter 通道插件，并持有实例避免被提前释放。
enum XingliPluginRegistry {
  private static var plugins: [AnyObject] = []

  /// 在引擎初始化时调用，一次性注册全部原生通道与事件通道。
  static func register(messenger: FlutterBinaryMessenger) {
    let instances: [AnyObject] = [
      TtsPlugin(messenger: messenger),
      SpeechPlugin(messenger: messenger),
      BulletinPreviewPlugin(messenger: messenger),
      AttachmentActionsPlugin(messenger: messenger),
      NotifyWidgetPlugin(messenger: messenger),
      NextDayReminderPlugin(messenger: messenger),
      AppIconPlugin(messenger: messenger),
      NativeLicensesPlugin(messenger: messenger),
      AppUpdatePlugin(messenger: messenger),
      WebProxyPlugin(messenger: messenger),
      DiagnosticLoggingPlugin(messenger: messenger),
    ]
    plugins = instances
  }
}
