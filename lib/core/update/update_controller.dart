import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../logging/app_log.dart';
import 'update_api.dart';
import 'update_installer.dart';
import 'update_models.dart';
import 'update_store.dart';

/// 在线更新所处的阶段。
enum AppUpdatePhase {
  /// 还没检查过。
  idle,
  checking,
  upToDate,
  available,
  downloading,
  ready,
  failed,
}

/// 在线更新的界面状态。
@immutable
class AppUpdateState {
  const AppUpdateState({
    this.phase = AppUpdatePhase.idle,
    this.release,
    this.progress = 0,
    this.error,
    this.apkPath,
    this.currentVersion,
  });

  final AppUpdatePhase phase;
  final AppRelease? release;

  /// 下载进度，0–1。
  final double progress;

  /// 可直接展示的错误提示。
  final String? error;

  /// 下载完成的安装包路径。
  final String? apkPath;

  /// 最近一次检查时读取到的当前安装版本，用于提示跨版本直接升级。
  final String? currentVersion;

  bool get hasUpdate =>
      phase == AppUpdatePhase.available ||
      phase == AppUpdatePhase.downloading ||
      phase == AppUpdatePhase.ready;

  AppUpdateState copyWith({
    AppUpdatePhase? phase,
    AppRelease? release,
    double? progress,
    String? error,
    String? apkPath,
    String? currentVersion,
    bool clearError = false,
    bool clearApk = false,
    bool clearRelease = false,
  }) => AppUpdateState(
    phase: phase ?? this.phase,
    release: clearRelease ? null : (release ?? this.release),
    progress: progress ?? this.progress,
    error: clearError ? null : (error ?? this.error),
    apkPath: clearApk ? null : (apkPath ?? this.apkPath),
    currentVersion: currentVersion ?? this.currentVersion,
  );
}

/// 应用内更新：检查 GitHub Release、下载安装包、交给系统安装器。
///
/// 启动时静默检查，每天最多一次；「关于」页可以随时手动检查。检查结果只
/// 保存在内存，上次检查时间落盘用于控制自动检查频率。
class AppUpdateController extends ValueNotifier<AppUpdateState> {
  AppUpdateController({
    AppUpdateApi? api,
    AppUpdateInstaller? installer,
    AppUpdateStore? store,
    Future<String?> Function()? currentVersion,
    DateTime Function()? now,
  }) : _api = api ?? AppUpdateApi(),
       _installer = installer ?? const AppUpdateInstaller(),
       _store = store ?? AppUpdateStore(),
       _currentVersion = currentVersion ?? _readVersion,
       _now = now ?? DateTime.now,
       super(const AppUpdateState());

  static final instance = AppUpdateController();

  static final _log = AppLog.logger('core.update');

  /// 两次自动检查之间的最短间隔。
  static const autoCheckInterval = Duration(hours: 24);

  final AppUpdateApi _api;
  final AppUpdateInstaller _installer;
  final AppUpdateStore _store;
  final Future<String?> Function() _currentVersion;
  final DateTime Function() _now;

  bool get installSupported => _installer.supported;

  /// 当前发现的版本是否应自动弹出更新面板。
  ///
  /// 用户点过「以后再说」的同一版本不再自动打扰；出现更高版本时仍会提醒。
  /// 手动检查不受此限制。
  bool get shouldAutoPromptUpdate {
    if (!value.hasUpdate) return false;
    final release = value.release;
    if (release == null) return false;
    final dismissed = _store.dismissedVersion;
    if (dismissed == null || dismissed.isEmpty) return true;
    return isNewerVersion(release.version, dismissed);
  }

  /// iOS 上发布资产是未签名 IPA，需要交回系统分享面板由「全能签」等工具安装。
  static bool get _isIOS => defaultTargetPlatform == TargetPlatform.iOS;

  Future<void>? _autoChecking;

  /// 启动与回到前台时调用：距上次成功检查不足一天就跳过；并发调用合流。
  Future<void> maybeAutoCheck() {
    final current = _autoChecking;
    if (current != null) return current;
    final task = _maybeAutoCheck();
    _autoChecking = task;
    return task.whenComplete(() {
      if (identical(_autoChecking, task)) _autoChecking = null;
    });
  }

  Future<void> _maybeAutoCheck() async {
    if (_busy) return;
    await _store.load();
    final last = _store.lastCheckedAt;
    if (last != null && _now().difference(last) < autoCheckInterval) return;
    await checkForUpdates();
  }

  /// 记录当前版本已点过「以后再说」；同一版本不再自动弹更新面板。
  Future<void> dismissRelease(String version) => _store.dismissVersion(version);

  /// 查询最新版本；失败时把原因写进 [value] 的 `error`。
  Future<void> checkForUpdates() async {
    if (_busy) return;
    value = value.copyWith(
      phase: AppUpdatePhase.checking,
      progress: 0,
      clearError: true,
      clearApk: true,
      clearRelease: true,
    );
    try {
      final current = await _currentVersion();
      if (current == null || current.trim().isEmpty) {
        throw const AppUpdateException('无法读取当前版本号，请到 GitHub Releases 手动下载');
      }
      // 查询公开 Release 列表，直接选出比当前版本新的最高可用版本；
      // 跳过中间版本，不要求逐个安装。
      final selection = await _api.fetchUpdate(current);
      // 能正常拿到响应就算完成了一次检查，避免每次冷启动都重试。
      await _store.recordCheck(_now());
      if (selection.release == null) {
        if (selection.newerWithoutAssetTag case final tag?) {
          value = value.copyWith(
            phase: AppUpdatePhase.failed,
            currentVersion: current,
            error: _isIOS
                ? '最新版本 $tag 没有 iOS 安装包（未签名 IPA），请到 GitHub Releases 手动下载'
                : '最新版本 $tag 没有安卓安装包，请到 GitHub Releases 手动下载',
          );
          return;
        }
        value = value.copyWith(
          phase: AppUpdatePhase.upToDate,
          currentVersion: current,
        );
        return;
      }
      final release = selection.release!;
      _log.info(
        'update.available',
        fields: {'current': current, 'latest': release.version},
      );
      value = value.copyWith(
        phase: AppUpdatePhase.available,
        currentVersion: current,
        release: release,
      );
    } on AppUpdateException catch (error, stackTrace) {
      _log.warning('update.check_failed', error: error, stackTrace: stackTrace);
      value = value.copyWith(
        phase: AppUpdatePhase.failed,
        error: error.message,
      );
    } catch (error, stackTrace) {
      _log.warning('update.check_error', error: error, stackTrace: stackTrace);
      value = value.copyWith(
        phase: AppUpdatePhase.failed,
        error: '检查更新失败，请稍后重试',
      );
    }
  }

  /// 下载当前发现的安装包。
  Future<void> downloadUpdate() async {
    final release = value.release;
    if (_busy || release == null) return;
    final asset = release.asset;
    if (asset == null) {
      value = value.copyWith(
        phase: AppUpdatePhase.failed,
        error: _isIOS ? '这个版本没有 iOS 安装包' : '这个版本没有安卓安装包',
      );
      return;
    }
    value = value.copyWith(
      phase: AppUpdatePhase.downloading,
      progress: 0,
      clearError: true,
    );
    try {
      final path = await _api.download(
        asset,
        onProgress: (received, total) {
          final expected = total > 0 ? total : asset.size;
          if (expected <= 0) return;
          final next = (received / expected).clamp(0.0, 1.0);
          // 换镜像会从 0 重新计数，进度只向前走。
          if (next > value.progress) {
            value = value.copyWith(progress: next);
          }
        },
      );
      _log.info('update.downloaded');
      value = value.copyWith(
        phase: AppUpdatePhase.ready,
        apkPath: path,
        progress: 1,
      );
    } on AppUpdateException catch (error, stackTrace) {
      _log.warning(
        'update.download_failed',
        error: error,
        stackTrace: stackTrace,
      );
      value = value.copyWith(
        phase: AppUpdatePhase.failed,
        error: error.message,
      );
    } catch (error, stackTrace) {
      _log.warning(
        'update.download_error',
        error: error,
        stackTrace: stackTrace,
      );
      value = value.copyWith(phase: AppUpdatePhase.failed, error: '下载失败，请稍后重试');
    }
  }

  /// 把下载好的安装包交给系统安装器。
  Future<AppUpdateInstallStatus> installDownloaded() async {
    final path = value.apkPath;
    if (path == null) return AppUpdateInstallStatus.missingFile;
    final status = await _installer.install(path);
    if (status == AppUpdateInstallStatus.missingFile) {
      value = value.copyWith(
        phase: AppUpdatePhase.failed,
        error: '安装包已被系统清理，请重新下载',
        clearApk: true,
      );
    }
    return status;
  }

  /// 打开「安装未知应用」授权页；返回是否成功拉起系统设置。
  Future<bool> openInstallPermissionSettings() =>
      _installer.openInstallPermissionSettings();

  bool get _busy =>
      value.phase == AppUpdatePhase.checking ||
      value.phase == AppUpdatePhase.downloading;

  static Future<String?> _readVersion() async {
    try {
      return (await PackageInfo.fromPlatform()).version;
    } catch (error, stackTrace) {
      _log.debug(
        'version.unavailable',
        fields: {'error_type': error.runtimeType.toString()},
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }
}
