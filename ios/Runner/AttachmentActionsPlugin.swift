import Flutter
import UIKit

/// 解析并校验只位于应用临时或缓存目录内的普通文件。
enum XingliFileSandbox {
  /// 返回规范化后的临时目录与缓存目录根路径。
  private static func rootPaths() -> [String] {
    var roots: [String] = [
      FileManager.default.temporaryDirectory
        .resolvingSymlinksInPath()
        .standardizedFileURL
        .path,
    ]
    if let caches = FileManager.default.urls(
      for: .cachesDirectory,
      in: .userDomainMask
    ).first {
      roots.append(
        caches.resolvingSymlinksInPath().standardizedFileURL.path
      )
    }
    return roots
  }

  /// 把传入路径解析为普通文件 URL；目标在沙箱根外、是目录或不存在时返回 nil。
  static func allowedFile(atPath rawPath: String) -> URL? {
    guard !rawPath.isEmpty else { return nil }
    let url = URL(fileURLWithPath: rawPath)
      .resolvingSymlinksInPath()
      .standardizedFileURL
    let path = url.path
    let inside = rootPaths().contains { root in
      let prefix = root.hasSuffix("/") ? root : root + "/"
      return path.hasPrefix(prefix)
    }
    guard inside else { return nil }
    var isDirectory: ObjCBool = false
    let exists = FileManager.default.fileExists(
      atPath: path,
      isDirectory: &isDirectory
    )
    return exists && !isDirectory.boolValue ? url : nil
  }
}

/// 把应用临时目录内的附件或安装包交给系统「用其他应用打开 / 分享」面板。
final class AttachmentActionsPlugin: NSObject {
  private let channel: FlutterMethodChannel
  private var documentController: UIDocumentInteractionController?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "com.itsupergod.xingli/attachment_actions",
      binaryMessenger: messenger
    )
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call: call, result: result)
    }
  }

  private func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "open" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let args = call.arguments as? [String: Any],
          let rawPath = args["path"] as? String,
          !rawPath.isEmpty else {
      result(FlutterError(code: "action_failed", message: "无法处理此附件", details: nil))
      return
    }
    guard let fileURL = XingliFileSandbox.allowedFile(atPath: rawPath) else {
      result(FlutterError(code: "action_failed", message: "无法处理此附件", details: nil))
      return
    }
    DispatchQueue.main.async { [weak self] in
      guard let self else {
        result(FlutterError(code: "action_failed", message: "无法处理此附件", details: nil))
        return
      }
      guard let presenter = Self.topViewController() else {
        result(FlutterError(code: "action_failed", message: "无法处理此附件", details: nil))
        return
      }
      let controller = UIDocumentInteractionController(url: fileURL)
      controller.delegate = self
      self.documentController = controller
      let anchor = CGRect(
        x: presenter.view.bounds.midX,
        y: presenter.view.bounds.midY,
        width: 1,
        height: 1
      )
      let presented = controller.presentOptionsMenu(
        from: anchor,
        in: presenter.view,
        animated: true
      )
      if presented {
        result(nil)
      } else {
        self.documentController = nil
        result(FlutterError(
          code: "no_app",
          message: "本机没有可打开此附件的应用",
          details: nil
        ))
      }
    }
  }

  private static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
    let window = scenes
      .flatMap { $0.windows }
      .first(where: { $0.isKeyWindow }) ?? scenes.flatMap { $0.windows }.first
    guard var controller = window?.rootViewController else { return nil }
    while let presented = controller.presentedViewController,
          !presented.isBeingDismissed {
      controller = presented
    }
    return controller
  }
}

extension AttachmentActionsPlugin: UIDocumentInteractionControllerDelegate {
  func documentInteractionControllerViewControllerForPreview(
    _ controller: UIDocumentInteractionController
  ) -> UIViewController {
    Self.topViewController() ?? UIViewController()
  }

  func documentInteractionControllerDidDismissOptionsMenu(
    _ controller: UIDocumentInteractionController
  ) {
    documentController = nil
  }
}
