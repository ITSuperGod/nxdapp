/// GitHub Release 元数据与安装包的可选地址。
///
/// 下载候选保持短小，避免多个失效镜像串行超时；每个候选仍需通过安装包校验。
library;

/// 一个下载候选。
class UpdateSource {
  const UpdateSource(this.label, this.url);

  /// 镜像名称，只用于日志和失败提示。
  final String label;
  final String url;

  @override
  String toString() => '$label: $url';
}

/// 给 GitHub 安装包地址生成按优先级排列的下载候选。
///
/// [downloadUrl] 形如
/// `https://github.com/owner/repo/releases/download/v1.0.0/app.apk`；
/// 不是这个形状（例如以后换成别的托管）时只返回原地址。
List<UpdateSource> buildUpdateSources(String downloadUrl) {
  final uri = Uri.tryParse(downloadUrl);
  final segments = uri?.pathSegments ?? const <String>[];
  final isGithubAsset =
      uri != null &&
      uri.host == 'github.com' &&
      segments.length >= 6 &&
      segments[2] == 'releases' &&
      segments[3] == 'download';
  if (!isGithubAsset) {
    return [UpdateSource('原始地址', downloadUrl)];
  }

  final sources = <UpdateSource>[];
  final seen = <String>{};

  void add(String label, String url) {
    if (seen.add(url)) sources.add(UpdateSource(label, url));
  }

  // 这些候选在当前环境通过 APK 响应与长度检查。失效地址已移除，减少串行等待。
  add('gh-proxy.com', 'https://gh-proxy.com/$downloadUrl');
  add('ghproxy.net', 'https://ghproxy.net/$downloadUrl');
  add('ghfast.top', 'https://ghfast.top/$downloadUrl');
  // 直链保留为最终回退。
  add('GitHub 直链', downloadUrl);
  return sources;
}

/// 给 GitHub Releases API 生成按优先级排列的公开元数据地址。
List<UpdateSource> buildReleaseSources(String endpoint) {
  final uri = Uri.tryParse(endpoint);
  if (uri == null || uri.host != 'api.github.com') {
    return [UpdateSource('原始地址', endpoint)];
  }
  return [
    UpdateSource('gh-proxy.com', 'https://gh-proxy.com/$endpoint'),
    UpdateSource('GitHub API', endpoint),
  ];
}
