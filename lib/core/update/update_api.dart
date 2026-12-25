import 'dart:io';

import 'package:dio/dio.dart';

import '../app_directories.dart';
import '../config/api_endpoints.dart';
import '../logging/app_log.dart';
import 'update_models.dart';
import 'update_source.dart';

/// 检查更新、下载安装包时可直接展示给用户的错误。
class AppUpdateException implements Exception {
  const AppUpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 把 Dio 的失败原因翻成中文提示；日志里仍记录原始异常。
String describeUpdateNetworkError(DioException error) => switch (error.type) {
  DioExceptionType.connectionTimeout ||
  DioExceptionType.sendTimeout ||
  DioExceptionType.receiveTimeout => '连接更新服务器超时，请稍后重试',
  DioExceptionType.badResponse when error.response?.statusCode == 403 =>
    '更新检查太频繁，请稍后再试',
  DioExceptionType.badResponse =>
    '更新服务器返回 ${error.response?.statusCode ?? '错误'}',
  DioExceptionType.connectionError => '无法连接更新服务器，请检查网络',
  _ => '检查更新失败，请稍后重试',
};

/// 读取 GitHub Release 列表并下载安装包（安卓 APK 或 iOS 未签名 IPA）。
///
/// 查询只带公开的 `Accept` 头，不携带门户 Cookie、学号或任何个人数据。
/// 下载按 [buildUpdateSources] 的镜像顺序逐个尝试，任何一份都必须通过
/// 大小与 ZIP 文件头校验（APK 与 IPA 都是 ZIP），避免把镜像的错误页当安装包交给系统。
class AppUpdateApi {
  AppUpdateApi({Dio? dio, Dio? downloadDio})
    : _dio = dio ?? Dio(_baseOptions()),
      _downloadDio = downloadDio ?? Dio(_baseOptions());

  static final _log = AppLog.logger('core.update.api');

  static const _assetDirectory = 'updates';

  final Dio _dio;
  final Dio _downloadDio;

  static BaseOptions _baseOptions() => BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 30),
    headers: const {'User-Agent': 'Xingli-Update'},
  );

  /// 读取公开 Release 列表，挑出比 [currentVersion] 新的最高可用版本。
  ///
  /// 仓库还没有发布版本时返回空结果；没有任何新版本时也返回空结果；有更新版本
  /// 但都缺少当前平台安装包时通过 [AppUpdateSelection.newerWithoutAssetTag]
  /// 告知最高版本号，由界面提示用户手动下载。
  Future<AppUpdateSelection> fetchUpdate(
    String currentVersion, {
    CancelToken? cancelToken,
  }) async {
    DioException? lastError;
    for (final source in buildReleaseSources(kAppReleaseEndpoint)) {
      try {
        final response = await _dio.get<Object?>(
          source.url,
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.json,
            headers: const {'Accept': 'application/vnd.github+json'},
            receiveTimeout: const Duration(seconds: 6),
            connectTimeout: const Duration(seconds: 4),
          ),
        );
        if (response.statusCode == 404) {
          _log.info('release.none', fields: {'source': source.label});
          return const AppUpdateSelection();
        }
        if (response.data is! List) {
          throw const FormatException('Release 响应格式无效');
        }
        final selection = selectAppUpdate(
          response.data,
          currentVersion: currentVersion,
          preferIpa: Platform.isIOS,
        );
        _log.info(
          'releases.fetched',
          fields: {
            'source': source.label,
            'status_code': response.statusCode,
            'tag': selection.release?.tag,
            'has_asset': selection.release?.asset != null,
            'newer_without_asset': selection.newerWithoutAssetTag,
          },
        );
        return selection;
      } on DioException catch (error, stackTrace) {
        if (error.response?.statusCode == 404 &&
            source.label == 'GitHub API') {
          _log.info('release.none', fields: {'source': source.label});
          return const AppUpdateSelection();
        }
        lastError = error;
        _log.warning(
          'release.source_failed',
          error: error,
          stackTrace: stackTrace,
          fields: {'source': source.label},
        );
      } on FormatException catch (error, stackTrace) {
        _log.warning(
          'release.source_invalid',
          error: error,
          stackTrace: stackTrace,
          fields: {'source': source.label},
        );
      }
    }
    final error = lastError;
    if (error != null) {
      _log.warning('release.failed', error: error, stackTrace: error.stackTrace);
      throw AppUpdateException(describeUpdateNetworkError(error));
    }
    throw const AppUpdateException('更新服务器返回的数据无效');
  }

  /// 下载安装包并返回本地路径；所有镜像都失败时抛 [AppUpdateException]。
  Future<String> download(
    AppReleaseAsset asset, {
    Directory? directory,
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final dir = directory ?? await _defaultDirectory();
    await dir.create(recursive: true);
    await _clearDirectory(dir);
    final target = File(
      '${dir.path}${Platform.pathSeparator}${_safeFileName(asset.name)}',
    );
    final sources = buildUpdateSources(asset.downloadUrl);
    final failed = <String>[];

    for (final source in sources) {
      final temporary = File('${target.path}.part');
      try {
        await _downloadDio.download(
          source.url,
          temporary.path,
          cancelToken: cancelToken,
          deleteOnError: true,
          onReceiveProgress: onProgress,
          options: Options(
            followRedirects: true,
            receiveTimeout: const Duration(minutes: 2),
          ),
        );
        final length = await temporary.length();
        if (asset.size > 0 && length != asset.size) {
          throw AppUpdateException('安装包大小不符（$length/${asset.size} 字节）');
        }
        if (!await _looksLikeZip(temporary)) {
          throw const AppUpdateException('下载到的不是安装包');
        }
        if (await target.exists()) await target.delete();
        await temporary.rename(target.path);
        _log.info(
          'download.ok',
          fields: {'source': source.label, 'bytes': length},
        );
        return target.path;
      } on DioException catch (error, stackTrace) {
        failed.add(source.label);
        _log.warning(
          'download.failed',
          error: error,
          stackTrace: stackTrace,
          fields: {'source': source.label},
        );
        await _deleteQuietly(temporary);
      } on AppUpdateException catch (error, stackTrace) {
        failed.add(source.label);
        _log.warning(
          'download.rejected',
          fields: {'source': source.label},
          error: error,
          stackTrace: stackTrace,
        );
        await _deleteQuietly(temporary);
      }
    }
    throw AppUpdateException(
      failed.isEmpty ? '没有可用的下载地址' : '所有下载地址都失败了（已尝试 ${failed.join('、')}）',
    );
  }

  /// 删除缓存目录里上一次留下的安装包。
  Future<void> clearCache() async {
    try {
      await _clearDirectory(await _defaultDirectory());
    } catch (error, stackTrace) {
      _log.warning('cache.clear_failed', error: error, stackTrace: stackTrace);
    }
  }

  static Future<Directory> _defaultDirectory() async {
    try {
      final base = await AppDirectories.temporary();
      return Directory('${base.path}${Platform.pathSeparator}$_assetDirectory');
    } catch (error, stackTrace) {
      _log.debug(
        'storage.unavailable',
        fields: {'error_type': error.runtimeType.toString()},
        error: error,
        stackTrace: stackTrace,
      );
      throw const AppUpdateException('无法创建下载目录');
    }
  }

  static Future<void> _clearDirectory(Directory dir) async {
    if (!await dir.exists()) return;
    await for (final entity in dir.list()) {
      if (entity is File) await _deleteQuietly(entity);
    }
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {
      // 删不掉只会浪费缓存空间，不影响本次更新。
    }
  }

  /// 安装包是 zip（APK 与 IPA 同理）：文件头必须是 `PK\x03\x04`，用来排除镜像的错误页。
  static Future<bool> _looksLikeZip(File file) async {
    final handle = await file.open();
    try {
      final header = await handle.read(4);
      return header.length == 4 &&
          header[0] == 0x50 &&
          header[1] == 0x4B &&
          header[2] == 0x03 &&
          header[3] == 0x04;
    } finally {
      await handle.close();
    }
  }

  static String _safeFileName(String raw) {
    final name = raw.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_').trim();
    if (name.isEmpty || name == '.' || name == '..') return 'xingli-update.apk';
    final lower = name.toLowerCase();
    if (lower.endsWith('.apk') || lower.endsWith('.ipa')) return name;
    return '$name.apk';
  }
}
