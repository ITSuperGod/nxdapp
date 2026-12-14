/// GitHub Release 安装包的可选下载地址。
///
/// GitHub 的下载直链在国内经常连不上。这里把同一个安装包换成几个公开镜像
/// 的地址，下载时按顺序尝试：镜像都失败才回落到 GitHub 直链。所有候选指向
/// 同一个文件和同一个版本，大小校验见 `update_api.dart`。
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

  final path = segments.join('/');
  final owner = segments[0];
  final repo = segments[1];
  final tag = segments[4];
  final file = segments.last;
  final sources = <UpdateSource>[];
  final seen = <String>{};

  void add(String label, String url) {
    if (seen.add(url)) sources.add(UpdateSource(label, url));
  }

  // 国内镜像优先：直链在校园网里经常被重置，先试通的镜像能更快出结果。
  add('gh-proxy', 'https://gh-proxy.com/$downloadUrl');
  add('ghproxy', 'https://ghproxy.net/$downloadUrl');
  add('bgithub', 'https://bgithub.xyz/$path');
  add('ur1', 'https://github.ur1.fun/$downloadUrl');
  add('gitclone', 'https://gitclone.com/github.com/$path');
  add(
    '清华镜像',
    'https://mirrors.tuna.tsinghua.edu.cn/github-release/$owner/$repo/$tag/$file',
  );
  // 直链放最后：能连通时速度最快，但失败等待时间也最长。
  add('GitHub 直链', downloadUrl);
  return sources;
}
