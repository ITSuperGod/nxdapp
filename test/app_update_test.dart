import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xingli/core/theme.dart';
import 'package:xingli/core/update/update_api.dart';
import 'package:xingli/core/update/update_controller.dart';
import 'package:xingli/core/update/update_models.dart';
import 'package:xingli/core/update/update_source.dart';
import 'package:xingli/core/update/update_store.dart';
import 'package:xingli/shell/profile/about/update_dialog.dart';

const _apkUrl =
    'https://github.com/ITSuperGod/nxdapp/releases/download/v0.3.8/'
    'xingli-v0.3.8-android-arm64.apk';

Map<String, Object?> _releaseJson({
  String tag = 'v0.3.8',
  String? assetName = 'xingli-v0.3.8-android-arm64.apk',
  String body = '  修复若干问题\n新增内容  ',
  bool draft = false,
  bool prerelease = false,
  int size = 24 * 1024 * 1024,
}) => {
  'tag_name': tag,
  'name': '星历 $tag',
  'body': body,
  'draft': draft,
  'prerelease': prerelease,
  'published_at': '2026-12-14T08:00:00Z',
  'assets': [
    if (assetName != null)
      {'name': assetName, 'size': size, 'browser_download_url': _apkUrl},
  ],
};

class _FakeApi extends AppUpdateApi {
  AppUpdateSelection selection = const AppUpdateSelection();
  AppUpdateException? error;
  int fetchCount = 0;
  String? requestedVersion;

  @override
  Future<AppUpdateSelection> fetchUpdate(
    String currentVersion, {
    CancelToken? cancelToken,
  }) async {
    fetchCount++;
    requestedVersion = currentVersion;
    if (error case final failure?) throw failure;
    return selection;
  }
}

AppUpdateController _controller(
  _FakeApi api, {
  String? current = '0.3.7',
  AppUpdateStore? store,
  DateTime Function()? now,
}) => AppUpdateController(
  api: api,
  store: store ?? AppUpdateStore(file: () async => null),
  currentVersion: () async => current,
  now: now ?? DateTime.now,
);

void main() {
  group('版本比较', () {
    test('按数字段比较而不是字符串比较', () {
      expect(compareAppVersions('0.3.10', '0.3.9'), greaterThan(0));
      expect(compareAppVersions('0.3.9', '0.3.10'), lessThan(0));
      expect(compareAppVersions('1.0.0', '1.0.0.0'), 0);
    });

    test('容忍 v 前缀、构建号与预发布后缀', () {
      expect(compareAppVersions('v0.3.8', '0.3.8'), 0);
      expect(compareAppVersions('0.3.8+12', '0.3.8'), 0);
      expect(compareAppVersions('0.3.8-beta.1', '0.3.8'), lessThan(0));
      expect(isNewerVersion('v0.3.8', '0.3.7'), isTrue);
      expect(isNewerVersion('0.3.7', '0.3.7'), isFalse);
    });

    test('安装包大小按 KB / MB 显示', () {
      expect(formatApkSize(0), '');
      expect(formatApkSize(5 * 1024 * 1024), '5.0 MB');
      expect(formatApkSize(1536), '2 KB');
    });
  });

  group('Release 解析', () {
    test('读取版本、更新说明并挑选 arm64 安装包', () {
      final release = AppRelease.tryParse(_releaseJson());
      expect(release, isNotNull);
      expect(release!.version, '0.3.8');
      expect(release.notes, '修复若干问题\n新增内容');
      expect(release.asset?.downloadUrl, _apkUrl);
      expect(release.asset?.size, 24 * 1024 * 1024);
      expect(release.publishedAt, isNotNull);
    });

    test('多个 APK 时优先 arm64，忽略非 APK 附件', () {
      final release = AppRelease.tryParse({
        'tag_name': 'v0.3.8',
        'assets': [
          {
            'name': 'xingli-arm32.apk',
            'size': 1,
            'browser_download_url': 'https://example.com/arm32.apk',
          },
          {
            'name': 'notes.txt',
            'size': 1,
            'browser_download_url': 'https://example.com/notes.txt',
          },
          {
            'name': 'xingli-arm64.apk',
            'size': 2,
            'browser_download_url': 'https://example.com/arm64.apk',
          },
        ],
      });
      expect(release!.asset?.name, 'xingli-arm64.apk');
    });

    test('没有 tag 或没有 APK 时按空处理', () {
      expect(AppRelease.tryParse({'name': 'no tag'}), isNull);
      expect(AppRelease.tryParse('oops'), isNull);
      final release = AppRelease.tryParse(_releaseJson(assetName: null));
      expect(release, isNotNull);
      expect(release!.asset, isNull);
    });

    test('iOS 优先选择未签名 IPA 并忽略 APK', () {
      const ipaUrl =
          'https://github.com/ITSuperGod/nxdapp/releases/download/v0.3.8/'
          'xingli-v0.3.8-ios-unsigned.ipa';
      final release = AppRelease.tryParse({
        'tag_name': 'v0.3.8',
        'assets': [
          {
            'name': 'xingli-v0.3.8-ios.ipa',
            'size': 1,
            'browser_download_url': 'https://example.com/ios.ipa',
          },
          {
            'name': 'xingli-v0.3.8-android-arm64.apk',
            'size': 2,
            'browser_download_url': _apkUrl,
          },
          {
            'name': 'xingli-v0.3.8-ios-unsigned.ipa',
            'size': 3,
            'browser_download_url': ipaUrl,
          },
        ],
      }, preferIpa: true);
      expect(release, isNotNull);
      expect(release!.asset?.name, 'xingli-v0.3.8-ios-unsigned.ipa');
      expect(release.asset?.downloadUrl, ipaUrl);
      expect(release.asset?.size, 3);
    });

    test('iOS 没有 IPA 附件时按空处理', () {
      final release = AppRelease.tryParse(_releaseJson(), preferIpa: true);
      expect(release, isNotNull);
      expect(release!.asset, isNull);
    });
  });

  group('Release 列表选址', () {
    test('跳过中间版本直接选中最高可用版本并汇总更新说明', () {
      final selection = selectAppUpdate([
        _releaseJson(tag: 'v0.3.8', body: '八'),
        _releaseJson(tag: 'v0.3.10', body: '十'),
        _releaseJson(tag: 'v0.3.9', body: '九'),
        _releaseJson(tag: 'v0.3.7', body: '七'),
      ], currentVersion: '0.3.7');
      final release = selection.release;
      expect(release, isNotNull);
      expect(release!.version, '0.3.10');
      expect(selection.newerWithoutAssetTag, isNull);
      expect(release.notes, 'v0.3.10\n十\n\nv0.3.9\n九\n\nv0.3.8\n八');
      expect(release.notes, isNot(contains('v0.3.7')));
    });

    test('最新版本缺少安装包时跳过它并继续选择较低的新版本', () {
      final selection = selectAppUpdate([
        _releaseJson(tag: 'v0.4.0', assetName: null, body: '四'),
        _releaseJson(tag: 'v0.3.9', body: '九'),
      ], currentVersion: '0.3.8');
      expect(selection.release?.version, '0.3.9');
      expect(selection.release?.notes, '九');
      expect(selection.newerWithoutAssetTag, isNull);
    });

    test('所有新版本都缺安装包时返回缺少安装包的最高版本号', () {
      final selection = selectAppUpdate([
        _releaseJson(tag: 'v0.4.0', assetName: null),
        _releaseJson(tag: 'v0.3.9', assetName: null),
      ], currentVersion: '0.3.8');
      expect(selection.release, isNull);
      expect(selection.hasUpdate, isFalse);
      expect(selection.newerWithoutAssetTag, 'v0.4.0');
    });

    test('过滤草稿、预发布以及与当前相同或更旧的版本', () {
      final onlyIgnored = selectAppUpdate([
        _releaseJson(tag: 'v0.5.0', draft: true),
        _releaseJson(tag: 'v0.4.9', prerelease: true),
        _releaseJson(tag: 'v0.3.7'),
        _releaseJson(tag: 'v0.3.6'),
      ], currentVersion: '0.3.7');
      expect(onlyIgnored.release, isNull);
      expect(onlyIgnored.newerWithoutAssetTag, isNull);

      final older = selectAppUpdate([
        _releaseJson(tag: 'v0.3.6'),
      ], currentVersion: '0.3.7');
      expect(older.hasUpdate, isFalse);
    });

    test('iOS 按未签名 IPA 选址并跳过只有安卓包的版本', () {
      const ipaUrl =
          'https://github.com/ITSuperGod/nxdapp/releases/download/v0.3.9/'
          'xingli-v0.3.9-ios-unsigned.ipa';
      final selection = selectAppUpdate(
        [
          _releaseJson(tag: 'v0.4.0'),
          {
            ..._releaseJson(tag: 'v0.3.9', body: '九'),
            'assets': [
              {
                'name': 'xingli-v0.3.9-ios-unsigned.ipa',
                'size': 3,
                'browser_download_url': ipaUrl,
              },
            ],
          },
        ],
        currentVersion: '0.3.8',
        preferIpa: true,
      );
      expect(selection.release?.version, '0.3.9');
      expect(selection.release?.asset?.name, 'xingli-v0.3.9-ios-unsigned.ipa');
      expect(selection.release?.asset?.downloadUrl, ipaUrl);
    });

    test('只有目标版本有说明时保留原文，不额外添加版本标题', () {
      final selection = selectAppUpdate([
        _releaseJson(tag: 'v0.3.9', body: '  修复若干问题\n新增内容  '),
        _releaseJson(tag: 'v0.3.8', body: '   '),
      ], currentVersion: '0.3.7');
      expect(selection.release?.version, '0.3.9');
      expect(selection.release?.notes, '修复若干问题\n新增内容');
    });

    test('只有中间版本有说明时按版本标题汇总', () {
      final selection = selectAppUpdate([
        _releaseJson(tag: 'v0.3.9', body: '   '),
        _releaseJson(tag: 'v0.3.8', body: '  八  '),
      ], currentVersion: '0.3.7');
      expect(selection.release?.version, '0.3.9');
      expect(selection.release?.notes, 'v0.3.8\n八');
    });
  });

  group('镜像地址', () {
    test('GitHub 安装包生成镜像链并以直链收尾', () {
      final sources = buildUpdateSources(_apkUrl);
      final urls = sources.map((source) => source.url).toList();
      expect(urls, contains('https://gh-proxy.com/$_apkUrl'));
      expect(urls, contains('https://ghproxy.net/$_apkUrl'));
      expect(urls, contains('https://github.ur1.fun/$_apkUrl'));
      expect(
        urls,
        contains(
          'https://bgithub.xyz/ITSuperGod/nxdapp/releases/download/v0.3.8/'
          'xingli-v0.3.8-android-arm64.apk',
        ),
      );
      expect(
        urls,
        contains(
          'https://gitclone.com/github.com/ITSuperGod/nxdapp/'
          'releases/download/v0.3.8/xingli-v0.3.8-android-arm64.apk',
        ),
      );
      expect(
        urls,
        contains(
          'https://mirrors.tuna.tsinghua.edu.cn/github-release/'
          'ITSuperGod/nxdapp/v0.3.8/xingli-v0.3.8-android-arm64.apk',
        ),
      );
      expect(sources.last.url, _apkUrl);
      expect(urls.toSet().length, urls.length);
    });

    test('非 GitHub 地址原样返回', () {
      final sources = buildUpdateSources('https://example.com/app.apk');
      expect(sources, hasLength(1));
      expect(sources.single.url, 'https://example.com/app.apk');
    });
  });

  group('更新检查', () {
    test('落后多个版本时直接发现最高可用版本并记录检查时间', () async {
      final api = _FakeApi()
        ..selection = selectAppUpdate([
          _releaseJson(tag: 'v0.3.8', body: '八'),
          _releaseJson(tag: 'v0.3.10', body: '十'),
          _releaseJson(tag: 'v0.3.9', body: '九'),
        ], currentVersion: '0.3.7');
      final store = AppUpdateStore(file: () async => null);
      final controller = _controller(api, store: store);
      addTearDown(controller.dispose);

      await controller.checkForUpdates();

      expect(controller.value.phase, AppUpdatePhase.available);
      expect(controller.value.release?.version, '0.3.10');
      expect(controller.value.release?.notes, contains('v0.3.9'));
      expect(controller.value.release?.notes, contains('v0.3.8'));
      expect(controller.value.currentVersion, '0.3.7');
      expect(api.requestedVersion, '0.3.7');
      expect(store.lastCheckedAt, isNotNull);
    });

    test('同版本或没有发布版本时都算已是最新', () async {
      final api = _FakeApi()
        ..selection = selectAppUpdate([
          _releaseJson(tag: 'v0.3.7'),
        ], currentVersion: '0.3.7');
      final controller = _controller(api);
      addTearDown(controller.dispose);
      await controller.checkForUpdates();
      expect(controller.value.phase, AppUpdatePhase.upToDate);

      final empty = _FakeApi();
      final other = _controller(empty);
      addTearDown(other.dispose);
      await other.checkForUpdates();
      expect(other.value.phase, AppUpdatePhase.upToDate);
    });

    test('有更新版本但都缺少安装包时提示缺包而不是已是最新', () async {
      final api = _FakeApi()
        ..selection = selectAppUpdate([
          _releaseJson(tag: 'v0.4.0', assetName: null),
          _releaseJson(tag: 'v0.3.9', assetName: null),
        ], currentVersion: '0.3.8');
      final controller = _controller(api, current: '0.3.8');
      addTearDown(controller.dispose);

      await controller.checkForUpdates();

      expect(controller.value.phase, AppUpdatePhase.failed);
      expect(controller.value.phase, isNot(AppUpdatePhase.upToDate));
      expect(controller.value.error, contains('v0.4.0'));
      expect(controller.value.error, contains('安装包'));
    });

    test('网络失败给出可展示的原因', () async {
      final api = _FakeApi()
        ..error = const AppUpdateException('无法连接更新服务器，请检查网络');
      final controller = _controller(api);
      addTearDown(controller.dispose);

      await controller.checkForUpdates();

      expect(controller.value.phase, AppUpdatePhase.failed);
      expect(controller.value.error, '无法连接更新服务器，请检查网络');
    });

    test('读不到当前版本时不误报可更新', () async {
      final api = _FakeApi()
        ..selection = selectAppUpdate([
          _releaseJson(),
        ], currentVersion: '0.3.7');
      final controller = _controller(api, current: null);
      addTearDown(controller.dispose);

      await controller.checkForUpdates();

      expect(controller.value.phase, AppUpdatePhase.failed);
      expect(controller.value.error, contains('当前版本号'));
      expect(api.fetchCount, 0);
    });

    test('每天最多自动检查一次', () async {
      final now = DateTime(2026, 12, 14, 9);
      final api = _FakeApi()
        ..selection = selectAppUpdate([
          _releaseJson(),
        ], currentVersion: '0.3.7');
      final store = AppUpdateStore(file: () async => null)
        ..lastCheckedAt = now.subtract(const Duration(hours: 23));
      final controller = _controller(api, store: store, now: () => now);
      addTearDown(controller.dispose);

      await controller.maybeAutoCheck();
      expect(api.fetchCount, 0);

      store.lastCheckedAt = now.subtract(const Duration(hours: 25));
      await controller.maybeAutoCheck();
      expect(api.fetchCount, 1);
    });

    test('忽略同版本后不再自动提示，出现更高版本时重新提示', () async {
      final api = _FakeApi()
        ..selection = selectAppUpdate([
          _releaseJson(tag: 'v0.3.8'),
        ], currentVersion: '0.3.7');
      final store = AppUpdateStore(file: () async => null);
      final controller = _controller(api, store: store);
      addTearDown(controller.dispose);

      await controller.maybeAutoCheck();
      expect(controller.value.phase, AppUpdatePhase.available);
      expect(controller.shouldAutoPromptUpdate, isTrue);

      await controller.dismissRelease('0.3.8');
      expect(store.dismissedVersion, '0.3.8');
      expect(controller.shouldAutoPromptUpdate, isFalse);

      api.selection = selectAppUpdate([
        _releaseJson(tag: 'v0.3.9'),
      ], currentVersion: '0.3.7');
      await controller.checkForUpdates();
      expect(controller.value.release?.version, '0.3.9');
      expect(controller.shouldAutoPromptUpdate, isTrue);
    });

    test('忽略版本与检查时间一起落盘并在下次启动恢复', () async {
      final dir = await Directory.systemTemp.createTemp('update_store_test_');
      addTearDown(() async {
        try {
          if (await dir.exists()) await dir.delete(recursive: true);
        } on FileSystemException {
          // 临时目录清理失败不影响测试结果。
        }
      });
      final file = File('${dir.path}${Platform.pathSeparator}update.json');
      final checkedAt = DateTime.utc(2026, 12, 16, 8, 30);
      final first = AppUpdateStore(file: () async => file);
      await first.load();
      await first.recordCheck(checkedAt);
      await first.dismissVersion('v0.3.8');

      final second = AppUpdateStore(file: () async => file);
      await second.load();
      expect(second.dismissedVersion, '0.3.8');
      expect(second.lastCheckedAt?.toUtc(), checkedAt);
    });

    test('忽略记录文件损坏时安全降级', () async {
      final dir = await Directory.systemTemp.createTemp('update_store_bad_');
      addTearDown(() async {
        try {
          if (await dir.exists()) await dir.delete(recursive: true);
        } on FileSystemException {
          // 临时目录清理失败不影响测试结果。
        }
      });
      final file = File('${dir.path}${Platform.pathSeparator}update.json');
      await file.writeAsString('{bad');
      final store = AppUpdateStore(file: () async => file);
      await store.load();
      expect(store.lastCheckedAt, isNull);
      expect(store.dismissedVersion, isNull);

      await store.dismissVersion('0.3.9');
      final restored = AppUpdateStore(file: () async => file);
      await restored.load();
      expect(restored.dismissedVersion, '0.3.9');
    });
  });

  group('更新面板', () {
    testWidgets('点「以后再说」关闭后记录该版本，不再自动重复提醒', (tester) async {
      final api = _FakeApi()
        ..selection = selectAppUpdate([
          _releaseJson(tag: 'v0.3.8'),
        ], currentVersion: '0.3.7');
      final store = AppUpdateStore(file: () async => null);
      final controller = _controller(api, store: store);
      addTearDown(controller.dispose);
      await controller.checkForUpdates();

      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () =>
                      unawaited(showAppUpdateDialog(context, controller)),
                  child: const Text('打开更新'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开更新'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('update_dialog')), findsOneWidget);

      await tester.tap(find.text('以后再说'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('update_dialog')), findsNothing);
      expect(store.dismissedVersion, '0.3.8');
      expect(controller.shouldAutoPromptUpdate, isFalse);
    });
  });
}
