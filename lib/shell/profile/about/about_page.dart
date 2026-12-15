import 'dart:async';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../core/app_info.dart';
import '../../../core/app_snack_bar.dart';
import '../../../core/colors.dart';
import '../../../core/logging/app_log.dart';
import '../../../core/navigation/app_navigation.dart';
import '../../../core/update/update_controller.dart';
import 'update_dialog.dart';

/// 本次二次开发所基于的原开源项目仓库。
const String _upstreamRepoUrl = 'https://github.com/DuoHuo/nuist-sta-app';

/// 版本号展示格式：`v1.2.3 (45)`。
String formatAppVersion(String version, String buildNumber) =>
    buildNumber.isEmpty ? 'v$version' : 'v$version ($buildNumber)';

/// 关于页：应用图标、名称、版本号与法律信息入口。
class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  String? _version;
  int _versionTapCount = 0;
  Timer? _versionTapReset;

  AppUpdateController get _update => AppUpdateController.instance;

  @override
  void initState() {
    super.initState();
    _loadVersion();
    _update.addListener(_onUpdateChanged);
  }

  void _onUpdateChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(
          () => _version = formatAppVersion(info.version, info.buildNumber),
        );
      }
    } catch (_) {
      // 没有平台通道时不显示版本号。
    }
  }

  void _onVersionTap() {
    if (_version == null) return;
    _versionTapReset?.cancel();
    _versionTapCount++;
    if (_versionTapCount < 5) {
      _versionTapReset = Timer(const Duration(seconds: 3), () {
        _versionTapCount = 0;
      });
      return;
    }
    _versionTapCount = 0;
    AppLog.diagnosticsVisible.value = true;
    _message('已显示诊断与日志入口');
  }

  void _message(String text, {AppSnackBarTone tone = AppSnackBarTone.success}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(AppSnackBar(tone: tone, content: Text(text)));
  }

  /// 手动检查更新：有新版本就弹出更新面板，否则只给一句提示。
  Future<void> _checkForUpdate() async {
    final controller = _update;
    final current = controller.value;
    if (current.phase == AppUpdatePhase.checking ||
        current.phase == AppUpdatePhase.downloading) {
      return;
    }
    // 已经查到新版本或下好了安装包时直接打开面板，避免重新查询把进度丢掉。
    if (current.phase == AppUpdatePhase.available ||
        current.phase == AppUpdatePhase.ready) {
      await showAppUpdateDialog(context, controller);
      return;
    }
    await controller.checkForUpdates();
    if (!mounted) return;
    final state = controller.value;
    switch (state.phase) {
      case AppUpdatePhase.available:
        await showAppUpdateDialog(context, controller);
      case AppUpdatePhase.upToDate:
        _message('已是最新版本');
      case AppUpdatePhase.failed:
        _message(state.error ?? '检查更新失败，请稍后重试', tone: AppSnackBarTone.warning);
      default:
        break;
    }
  }

  @override
  void dispose() {
    _update.removeListener(_onUpdateChanged);
    _versionTapReset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final iconCacheSize = (72 * MediaQuery.devicePixelRatioOf(context)).round();
    return Scaffold(
      appBar: AppBar(title: const Text('关于')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          24,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.asset(
                'assets/images/app_icon.png',
                width: 72,
                height: 72,
                cacheWidth: iconCacheSize,
                cacheHeight: iconCacheSize,
                semanticLabel: '$kAppName 图标',
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            kAppName,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: palette.titleText,
              fontSize: 20,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _onVersionTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                _version ?? '',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.hint, fontSize: 13),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '基于多火社区开源项目 NUIST++ 二次开发',
            key: const Key('about_upstream_credit'),
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.hint, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(
            _upstreamRepoUrl,
            key: const Key('about_upstream_repo'),
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.accent, fontSize: 12),
          ),
          const SizedBox(height: 24),
          Material(
            color: palette.surface,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  key: const Key('about_privacy'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  leading: Icon(
                    Icons.privacy_tip_outlined,
                    color: palette.accent,
                  ),
                  title: const Text('隐私政策'),
                  trailing: Icon(Icons.chevron_right, color: palette.chevron),
                  onTap: () => AppNavigation.push(context, '/privacy'),
                ),
                Divider(height: 1, indent: 16, color: palette.rowDivider),
                ListTile(
                  key: const Key('about_licenses'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  leading: Icon(
                    Icons.description_outlined,
                    color: palette.accent,
                  ),
                  title: const Text('开源许可'),
                  trailing: Icon(Icons.chevron_right, color: palette.chevron),
                  onTap: () => AppNavigation.push(context, '/licenses'),
                ),
                Divider(height: 1, indent: 16, color: palette.rowDivider),
                ListTile(
                  key: const Key('about_check_update'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  leading: Icon(Icons.system_update_alt, color: palette.accent),
                  title: const Text('检查更新'),
                  subtitle: Text(
                    describeUpdateState(_update.value),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: palette.hint, fontSize: 12),
                  ),
                  trailing:
                      _update.value.phase == AppUpdatePhase.checking ||
                          _update.value.phase == AppUpdatePhase.downloading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.chevron_right, color: palette.chevron),
                  onTap: _checkForUpdate,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
