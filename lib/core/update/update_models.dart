/// 应用内更新的纯数据与版本比较，不碰网络和文件。
///
/// 更新检查读 GitHub Release：`tag_name` 是版本（如 `v0.3.8`），`assets`
/// 里是安卓安装包或 iOS 未签名 IPA。这里只做解析与比较，下载、安装分别由
/// `update_api` 与 `update_installer` 负责。
library;

/// Release 里的一个安装包附件。
class AppReleaseAsset {
  const AppReleaseAsset({
    required this.name,
    required this.size,
    required this.downloadUrl,
  });

  final String name;

  /// 服务端声明的字节数；未知时为 0。
  final int size;
  final String downloadUrl;
}

/// 一次 GitHub Release 里与更新相关的信息。
class AppRelease {
  const AppRelease({
    required this.tag,
    required this.name,
    required this.notes,
    this.publishedAt,
    this.asset,
  });

  /// 原始 tag，如 `v0.3.8`。
  final String tag;

  /// Release 标题；为空时回退到 [tag]。
  final String name;

  /// 更新说明（Markdown 原文）。
  final String notes;
  final DateTime? publishedAt;

  /// 选中的安装包附件：默认是 APK，iOS 上通过 [tryParse] 的 `preferIpa`
  /// 切换为 IPA；没有对应附件时为 null。
  final AppReleaseAsset? asset;

  /// 去掉前缀 `v` 的版本号。
  String get version => normalizeAppVersion(tag);

  /// 解析 GitHub Release 条目（列表元素或单个 Release）的 JSON；结构不对时返回 null。
  ///
  /// [preferIpa] 为 true 时挑选 iOS 未签名 IPA，否则保持默认的安卓 APK 选择。
  static AppRelease? tryParse(Object? raw, {bool preferIpa = false}) {
    if (raw is! Map) return null;
    final tag = raw['tag_name']?.toString().trim() ?? '';
    if (tag.isEmpty) return null;
    final name = raw['name']?.toString().trim() ?? '';
    final notes = raw['body']?.toString() ?? '';
    final published = DateTime.tryParse(raw['published_at']?.toString() ?? '');
    return AppRelease(
      tag: tag,
      name: name.isEmpty ? tag : name,
      notes: notes.trim(),
      publishedAt: published?.toLocal(),
      asset: preferIpa
          ? _pickIpaAsset(raw['assets'])
          : _pickApkAsset(raw['assets']),
    );
  }

  /// 挑选 iOS 未签名 IPA；没有 IPA 附件时返回 null。
  static AppReleaseAsset? _pickIpaAsset(Object? rawAssets) {
    if (rawAssets is! List) return null;
    final candidates = <AppReleaseAsset>[];
    for (final item in rawAssets) {
      if (item is! Map) continue;
      final name = item['name']?.toString().trim() ?? '';
      final url = item['browser_download_url']?.toString().trim() ?? '';
      if (!name.toLowerCase().endsWith('.ipa') || url.isEmpty) continue;
      final size = item['size'];
      candidates.add(
        AppReleaseAsset(
          name: name,
          size: size is num && size > 0 ? size.toInt() : 0,
          downloadUrl: url,
        ),
      );
    }
    if (candidates.isEmpty) return null;
    // 发布流程只产出 arm64 未签名 IPA；万一同时有多个，优先 unsigned 与 ios。
    for (final asset in candidates) {
      final lower = asset.name.toLowerCase();
      if (lower.contains('unsigned') && lower.contains('ios')) return asset;
    }
    for (final asset in candidates) {
      if (asset.name.toLowerCase().contains('unsigned')) return asset;
    }
    return candidates.first;
  }

  static AppReleaseAsset? _pickApkAsset(Object? rawAssets) {
    if (rawAssets is! List) return null;
    final candidates = <AppReleaseAsset>[];
    for (final item in rawAssets) {
      if (item is! Map) continue;
      final name = item['name']?.toString().trim() ?? '';
      final url = item['browser_download_url']?.toString().trim() ?? '';
      if (!name.toLowerCase().endsWith('.apk') || url.isEmpty) continue;
      final size = item['size'];
      candidates.add(
        AppReleaseAsset(
          name: name,
          size: size is num && size > 0 ? size.toInt() : 0,
          downloadUrl: url,
        ),
      );
    }
    if (candidates.isEmpty) return null;
    // 发布流程只产出 arm64 包；万一同时有别的架构，优先 arm64。
    for (final asset in candidates) {
      if (asset.name.contains('arm64')) return asset;
    }
    return candidates.first;
  }
}

/// 从 Release 列表中选出的更新结果。
class AppUpdateSelection {
  const AppUpdateSelection({this.release, this.newerWithoutAssetTag});

  /// 比当前版本新、且带当前平台可用安装包的最高版本；没有时为 null。
  final AppRelease? release;

  /// 确实存在更新的版本、但都没有当前平台安装包时的最高版本号 tag。
  ///
  /// [release] 为 null 时才有值，用于给用户明确提示「最新版本缺少安装包」，
  /// 而不是误报已是最新。
  final String? newerWithoutAssetTag;

  bool get hasUpdate => release != null;
}

/// 从 GitHub Release 列表里挑选可直接升级到的最新可用版本。
///
/// 支持跳过任意多个中间版本：只看比 [currentVersion] 新的正式版本，按版本号
/// 从高到低找第一个带当前平台安装包的版本；中间版本（含更新但缺安装包的版本）
/// 不会阻塞升级。同时把 [currentVersion] 到所选版本之间所有版本的更新说明按
/// 版本从新到旧汇总；只有一个版本有说明时保留原文，不额外加版本标题。
///
/// 草稿、预发布（`prerelease`）和结构不完整的条目会被忽略。
AppUpdateSelection selectAppUpdate(
  Object? rawReleases, {
  required String currentVersion,
  bool preferIpa = false,
}) {
  if (rawReleases is! List) return const AppUpdateSelection();
  final releases = <AppRelease>[];
  for (final item in rawReleases) {
    if (item is! Map) continue;
    if (item['draft'] == true || item['prerelease'] == true) continue;
    final release = AppRelease.tryParse(item, preferIpa: preferIpa);
    if (release != null) releases.add(release);
  }
  if (releases.isEmpty) return const AppUpdateSelection();
  releases.sort((a, b) {
    final order = compareAppVersions(b.version, a.version);
    if (order != 0) return order;
    final left = a.publishedAt;
    final right = b.publishedAt;
    if (left != null && right != null) return right.compareTo(left);
    return 0;
  });
  final newer = <AppRelease>[
    for (final release in releases)
      if (isNewerVersion(release.version, currentVersion)) release,
  ];
  if (newer.isEmpty) return const AppUpdateSelection();
  AppRelease? chosen;
  for (final release in newer) {
    if (release.asset != null) {
      chosen = release;
      break;
    }
  }
  if (chosen == null) {
    return AppUpdateSelection(newerWithoutAssetTag: newer.first.tag);
  }
  final withNotes = <AppRelease>[
    for (final release in newer)
      if (compareAppVersions(release.version, chosen.version) <= 0 &&
          release.notes.trim().isNotEmpty)
        release,
  ];
  final onlyChosenHasNotes =
      withNotes.length == 1 &&
      compareAppVersions(withNotes.single.version, chosen.version) == 0;
  final notes = onlyChosenHasNotes
      ? withNotes.single.notes.trim()
      : withNotes
            .map(
              (release) =>
                  '${_displayReleaseTag(release.tag)}\n${release.notes.trim()}',
            )
            .join('\n\n');
  return AppUpdateSelection(
    release: AppRelease(
      tag: chosen.tag,
      name: chosen.name,
      notes: notes,
      publishedAt: chosen.publishedAt,
      asset: chosen.asset,
    ),
  );
}

String _displayReleaseTag(String tag) {
  final trimmed = tag.trim();
  if (trimmed.startsWith('v') || trimmed.startsWith('V')) return trimmed;
  return 'v$trimmed';
}

/// 去掉 `v` 前缀与 `+构建号`，便于与 `PackageInfo.version` 比较。
String normalizeAppVersion(String raw) {
  var value = raw.trim();
  if (value.startsWith('v') || value.startsWith('V')) {
    value = value.substring(1);
  }
  final plus = value.indexOf('+');
  if (plus >= 0) value = value.substring(0, plus);
  return value.trim();
}

/// 比较两个版本号：返回正数表示 [a] 更新，负数表示 [b] 更新，0 表示同级。
///
/// 只按数字段比较（`0.3.10 > 0.3.9`）；预发布后缀（如 `-beta.2`）视为比同号
/// 正式版旧，方便先用 beta 测试再发正式版。
int compareAppVersions(String a, String b) {
  final left = _ParsedVersion.parse(a);
  final right = _ParsedVersion.parse(b);
  final length = left.numbers.length > right.numbers.length
      ? left.numbers.length
      : right.numbers.length;
  for (var i = 0; i < length; i++) {
    final x = i < left.numbers.length ? left.numbers[i] : 0;
    final y = i < right.numbers.length ? right.numbers[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  if (left.suffix == right.suffix) return 0;
  if (left.suffix.isEmpty) return 1;
  if (right.suffix.isEmpty) return -1;
  return left.suffix.compareTo(right.suffix);
}

/// [candidate] 是否比已安装的 [current] 新。
bool isNewerVersion(String candidate, String current) =>
    compareAppVersions(candidate, current) > 0;

/// 把字节数显示成「12.3 MB」；未知时返回空串。
String formatApkSize(int bytes) {
  if (bytes <= 0) return '';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

final class _ParsedVersion {
  const _ParsedVersion(this.numbers, this.suffix);

  final List<int> numbers;
  final String suffix;

  static _ParsedVersion parse(String raw) {
    final normalized = normalizeAppVersion(raw);
    final dash = normalized.indexOf('-');
    final base = dash >= 0 ? normalized.substring(0, dash) : normalized;
    final suffix = dash >= 0 ? normalized.substring(dash + 1) : '';
    final numbers = <int>[
      for (final part in base.split('.'))
        int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0,
    ];
    return _ParsedVersion(numbers, suffix);
  }
}
