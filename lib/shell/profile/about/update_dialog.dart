import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';

import '../../../core/app_snack_bar.dart';
import '../../../core/colors.dart';
import '../../../core/ui/miuix_dialog.dart';
import '../../../core/update/update_controller.dart';
import '../../../core/update/update_installer.dart';
import '../../../core/update/update_models.dart';

/// 「关于 → 检查更新」里的一行副标题。
String describeUpdateState(AppUpdateState state) => switch (state.phase) {
  AppUpdatePhase.idle => '点击检查新版本',
  AppUpdatePhase.checking => '正在检查…',
  AppUpdatePhase.upToDate => '已是最新版本',
  AppUpdatePhase.available => '发现新版本 v${state.release?.version ?? ''}',
  AppUpdatePhase.downloading => '正在下载 ${(state.progress * 100).round()}%',
  AppUpdatePhase.ready => '已下载 v${state.release?.version ?? ''}，点击安装',
  AppUpdatePhase.failed => state.error ?? '检查失败，请稍后重试',
};

/// 发现新版本后的更新面板：更新说明、下载进度与安装入口。
///
/// 面板关闭后记录当前版本已「以后再说」：同一版本不再自动弹出，但手动检查
/// 仍可打开；出现更高版本时自动提醒不受影响。
Future<void> showAppUpdateDialog(
  BuildContext context,
  AppUpdateController controller,
) async {
  final version = controller.value.release?.version;
  await showMiuixDialog<void>(
    context,
    title: '发现新版本',
    // 更新说明可能较长，放宽内容宽度。
    maxWidth: 480,
    builder: (context, dialog) =>
        _AppUpdateDialogContent(controller: controller, onClose: dialog.close),
  );
  if (version != null && version.isNotEmpty) {
    await controller.dismissRelease(version);
  }
}

class _AppUpdateDialogContent extends StatefulWidget {
  const _AppUpdateDialogContent({
    required this.controller,
    required this.onClose,
  });

  final AppUpdateController controller;
  final VoidCallback onClose;

  @override
  State<_AppUpdateDialogContent> createState() =>
      _AppUpdateDialogContentState();
}

class _AppUpdateDialogContentState extends State<_AppUpdateDialogContent> {
  String? _hint;
  bool _needsPermission = false;

  Future<void> _onPrimary(AppUpdateState state) async {
    final retryDownload =
        state.phase == AppUpdatePhase.available ||
        (state.phase == AppUpdatePhase.failed && state.apkPath == null);
    if (retryDownload) {
      if (state.release == null) return;
      setState(() {
        _hint = null;
        _needsPermission = false;
      });
      await widget.controller.downloadUpdate();
      return;
    }
    await _install();
  }

  bool get _isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> _install() async {
    if (_isIOS) {
      await _openIosPackage();
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _hint = null);
    final status = await widget.controller.installDownloaded();
    if (!mounted) return;
    switch (status) {
      case AppUpdateInstallStatus.started:
        widget.onClose();
        messenger
          ?..hideCurrentSnackBar()
          ..showSnackBar(AppSnackBar(content: const Text('请按系统提示完成安装')));
      case AppUpdateInstallStatus.permissionRequired:
        setState(() {
          _needsPermission = true;
          _hint = '需要先允许「星历」安装未知应用';
        });
      case AppUpdateInstallStatus.missingFile:
        setState(() => _hint = '安装包已被系统清理，请重新下载');
      case AppUpdateInstallStatus.unsupported:
        setState(() => _hint = '当前设备不支持应用内安装，请到 GitHub Releases 手动下载');
      case AppUpdateInstallStatus.failed:
        setState(() => _hint = '打开系统安装器失败，请到 GitHub Releases 手动下载');
    }
  }

  /// iOS 不允许应用内直接安装 IPA，把未签名安装包交给系统分享面板，
  /// 由用户选择「全能签」或文件 App 完成本地签名安装。
  Future<void> _openIosPackage() async {
    final path = widget.controller.value.apkPath;
    if (path == null) {
      setState(() => _hint = '安装包已被系统清理，请重新下载');
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _hint = null);
    try {
      await const MethodChannel('com.itsupergod.xingli/attachment_actions')
          .invokeMethod<void>('open', {
            'path': path,
            'mimeType': 'application/octet-stream',
          });
      if (!mounted) return;
      widget.onClose();
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          AppSnackBar(content: const Text('请选择「全能签」或文件 App 打开安装包')),
        );
    } on MissingPluginException {
      if (!mounted) return;
      setState(() => _hint = '当前设备不支持打开安装包，请到 GitHub Releases 手动下载');
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _hint = error.code == 'no_app'
            ? '没有可用于打开安装包的应用，请先安装「全能签」'
            : '打开安装包失败，请到 GitHub Releases 手动下载';
      });
    }
  }

  Future<void> _openPermissionSettings() async {
    final opened = await widget.controller.openInstallPermissionSettings();
    if (!mounted) return;
    setState(() {
      _hint = opened ? '已打开授权页，允许后再点「安装」' : '没有找到授权页，请在系统设置里允许安装未知应用';
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final primary = MiuixButtonDefaults.buttonColorsPrimary(context);
    return ValueListenableBuilder<AppUpdateState>(
      valueListenable: widget.controller,
      builder: (context, state, _) {
        final release = state.release;
        final size = formatApkSize(release?.asset?.size ?? 0);
        final isIOS = _isIOS;
        final downloading = state.phase == AppUpdatePhase.downloading;
        final ready =
            state.phase == AppUpdatePhase.ready ||
            (state.phase == AppUpdatePhase.failed && state.apkPath != null);
        final message = _hint ?? state.error;
        return Column(
          key: const Key('update_dialog'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  'v${release?.version ?? ''}',
                  style: TextStyle(
                    color: palette.titleText,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (size.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(
                    size,
                    style: TextStyle(color: palette.hint, fontSize: 12),
                  ),
                ],
              ],
            ),
            if (release?.publishedAt case final published?) ...[
              const SizedBox(height: 2),
              Text(
                '发布于 ${formatReleaseDate(published)}',
                style: TextStyle(color: palette.hint, fontSize: 12),
              ),
            ],
            if (state.currentVersion case final current?
                when current.isNotEmpty &&
                    release != null &&
                    isNewerVersion(release.version, current)) ...[
              const SizedBox(height: 2),
              Text(
                '当前 v$current → v${release.version}，可直接升级，无需逐个安装中间版本',
                style: TextStyle(color: palette.hint, fontSize: 12),
              ),
            ],
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                child: Text(
                  (release?.notes.isNotEmpty ?? false)
                      ? release!.notes
                      : '这个版本没有写更新说明。',
                  style: TextStyle(
                    color: palette.labelText,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
              ),
            ),
            if (isIOS) ...[
              const SizedBox(height: 8),
              Text(
                'iOS 版本以未签名 IPA 提供，请在「全能签」中覆盖安装，无需先卸载应用。',
                style: TextStyle(color: palette.hint, fontSize: 12),
              ),
            ] else ...[
              const SizedBox(height: 8),
              Text(
                '将覆盖安装并保留现有数据与登录状态，无需卸载应用。',
                style: TextStyle(color: palette.hint, fontSize: 12),
              ),
            ],
            if (downloading) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: state.progress > 0 ? state.progress : null,
              ),
              const SizedBox(height: 6),
              Text(
                '正在下载 ${(state.progress * 100).round()}%',
                style: TextStyle(color: palette.hint, fontSize: 12),
              ),
            ],
            if (message != null) ...[
              const SizedBox(height: 10),
              Text(
                message,
                style: TextStyle(color: palette.warning, fontSize: 12),
              ),
            ],
            if (_needsPermission) ...[
              const SizedBox(height: 4),
              MiuixTextButton(
                '去授权',
                key: const Key('update_dialog_permission'),
                minHeight: 36,
                onPressed: downloading ? null : _openPermissionSettings,
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: MiuixButton(
                    colors: primary,
                    onPressed: downloading ? null : widget.onClose,
                    child: Text(downloading ? '后台下载' : '以后再说'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: MiuixButton(
                    key: const Key('update_dialog_primary'),
                    onPressed: downloading ? null : () => _onPrimary(state),
                    child: Text(
                      downloading
                          ? '下载中'
                          : ready
                          ? (isIOS ? '打开安装包' : '安装更新')
                          : '下载更新',
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Release 的发布日期，按本机时区显示成 `2026-12-14`。
String formatReleaseDate(DateTime time) {
  final local = time.toLocal();
  final month = local.month.toString().padLeft(2, '0');
  final day = local.day.toString().padLeft(2, '0');
  return '${local.year}-$month-$day';
}
