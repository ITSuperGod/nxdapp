import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xingli/core/update/update_api.dart';
import 'package:xingli/core/update/update_controller.dart';
import 'package:xingli/core/update/update_models.dart';
import 'package:xingli/core/update/update_source.dart';
import 'package:xingli/core/update/update_store.dart';

const _apkUrl =
    'https://github.com/ITSuperGod/nxdapp/releases/download/v0.3.8/'
    'xingli-v0.3.8-android-arm64.apk';

Map<String, Object?> _releaseJson({
  String tag = 'v0.3.8',
  String? assetName = 'xingli-v0.3.8-android-arm64.apk',
  int size = 24 * 1024 * 1024,
}) => {
  'tag_name': tag,
  'name': '星历 $tag',
  'body': '  修复若干问题\n新增内容  ',
  'published_at': '2026-12-14T08:00:00Z',
  'assets': [
    if (assetName != null)
      {'name': assetName, 'size': size, 'browser_download_url': _apkUrl},
  ],
};

class _FakeApi extends AppUpdateApi {
  AppRelease? release;
  AppUpdateException? error;
  int fetchCount = 0;

  @override
  Future<AppRelease?> fetchLatest({CancelToken? cancelToken}) async {
    fetchCount++;
    if (error case final failure?) throw failure;
    return release;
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
    test('发现更高版本时进入可更新状态并记录检查时间', () async {
      final api = _FakeApi()..release = AppRelease.tryParse(_releaseJson());
      final store = AppUpdateStore(file: () async => null);
      final controller = _controller(api, store: store);
      addTearDown(controller.dispose);

      await controller.checkForUpdates();

      expect(controller.value.phase, AppUpdatePhase.available);
      expect(controller.value.release?.version, '0.3.8');
      expect(store.lastCheckedAt, isNotNull);
    });

    test('同版本或没有发布版本时都算已是最新', () async {
      final api = _FakeApi()
        ..release = AppRelease.tryParse(_releaseJson(tag: 'v0.3.7'));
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
      final api = _FakeApi()..release = AppRelease.tryParse(_releaseJson());
      final controller = _controller(api, current: null);
      addTearDown(controller.dispose);

      await controller.checkForUpdates();

      expect(controller.value.phase, AppUpdatePhase.failed);
      expect(controller.value.error, contains('当前版本号'));
    });

    test('每天最多自动检查一次', () async {
      final now = DateTime(2026, 12, 14, 9);
      final api = _FakeApi()..release = AppRelease.tryParse(_releaseJson());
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
  });
}
