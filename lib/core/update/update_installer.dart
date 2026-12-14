import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 调用系统安装器的结果。
enum AppUpdateInstallStatus {
  /// 系统安装界面已打开。
  started,

  /// 需要用户先在系统设置里允许「安装未知应用」。
  permissionRequired,

  /// 缺少原生实现（非 Android、测试环境或旧包）。
  unsupported,

  /// 安装包文件已被系统清理或路径不对。
  missingFile,

  /// 其他失败。
  failed,
}

/// 把下载好的安装包交给系统安装器（Android 原生 `AppUpdatePlugin.kt`）。
///
/// 方法通道 `com.itsupergod.xingli/app_update`，方法 `installApk` 与
/// `openInstallPermissionSettings`。渠道缺失时退化为「不支持」，由界面
/// 引导用户到 GitHub Releases 手动下载。
class AppUpdateInstaller {
  const AppUpdateInstaller();

  static const MethodChannel _channel = MethodChannel(
    'com.itsupergod.xingli/app_update',
  );

  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// 打开系统安装界面；安装完成后系统会自行覆盖安装当前应用。
  Future<AppUpdateInstallStatus> install(String path) async {
    if (!supported) return AppUpdateInstallStatus.unsupported;
    try {
      final result = await _channel.invokeMethod<String>('installApk', {
        'path': path,
      });
      return switch (result) {
        'started' => AppUpdateInstallStatus.started,
        'permission_required' => AppUpdateInstallStatus.permissionRequired,
        'missing_file' => AppUpdateInstallStatus.missingFile,
        _ => AppUpdateInstallStatus.failed,
      };
    } on MissingPluginException {
      return AppUpdateInstallStatus.unsupported;
    } on PlatformException {
      return AppUpdateInstallStatus.failed;
    }
  }

  /// 打开本应用的「安装未知应用」授权页。
  Future<bool> openInstallPermissionSettings() async {
    if (!supported) return false;
    try {
      await _channel.invokeMethod<void>('openInstallPermissionSettings');
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
