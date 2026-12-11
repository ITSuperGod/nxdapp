import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../logging/app_log.dart';
import 'portal_credentials.dart';

/// 统一门户学号密码的安全存储（Android Keystore / iOS Keychain）。
///
/// 明文密码只在内存里短暂存在，落盘由系统安全存储加密；任何地方都不要把
/// 凭据打到日志里。读到的结果会在内存缓存：每个小程序每次刷新都要问一句
/// 「绑了没」，没必要每次都过一遍平台通道。
class PortalCredentialStore {
  PortalCredentialStore._();
  static final _log = AppLog.logger('core.auth.credential_store');

  static const _key = 'nuist_portal_credentials';

  /// 旧版通行密钥的键名；升级后顺手清掉，避免私钥继续留在设备上。
  static const _legacyPasskeyKey = 'nuist_portal_passkey';

  static const _storage = FlutterSecureStorage();

  static PortalCredentials? _cached;
  static bool _loaded = false;

  /// 冷启动时各模块几乎同时询问绑定状态；共享同一次读取，避免重复解密和解析。
  static Future<PortalCredentials?>? _reading;

  /// 保存或删除后递增；此前发起的读取不再覆盖缓存。
  static int _generation = 0;

  /// 读取已保存的凭据；未绑定或存储不可用（如 widget 测试环境）时返回 null。
  static Future<PortalCredentials?> read() {
    if (_loaded) return Future.value(_cached);
    return _reading ??= _read().whenComplete(() => _reading = null);
  }

  static Future<PortalCredentials?> _read() async {
    final generation = _generation;
    try {
      final raw = await _storage.read(key: _key);
      final credentials = raw == null || raw.isEmpty
          ? null
          : PortalCredentials.tryParse(jsonDecode(raw));
      if (raw == null || raw.isEmpty) {
        // 老版本只存过通行密钥；这里做一次性清理，失败不影响登录。
        try {
          await _storage.delete(key: _legacyPasskeyKey);
        } catch (_) {}
      }
      if (generation != _generation) return _cached;
      _cached = credentials;
      _loaded = true;
      return _cached;
    } catch (error, stackTrace) {
      _log.warning('read_failed', error: error, stackTrace: stackTrace);
      // 存储不可用时不记为已加载，下次还会再试。
      return null;
    }
  }

  /// 保存凭据；写盘失败会向上抛，让绑定流程明确失败。
  static Future<void> save(PortalCredentials credentials) async {
    try {
      await _storage.write(
        key: _key,
        value: jsonEncode({'schemaVersion': 1, ...credentials.toJson()}),
      );
      _generation++;
      _cached = credentials;
      _loaded = true;
      _log.info('save.completed');
    } catch (error, stackTrace) {
      _log.error('save.failed', error: error, stackTrace: stackTrace);
      rethrow;
    }
  }

  static Future<void> delete() async {
    try {
      await _storage.delete(key: _key);
      _generation++;
      _cached = null;
      _loaded = true;
      _log.info('delete.completed');
    } catch (error, stackTrace) {
      _log.error('delete.failed', error: error, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// 切换账号或测试时丢弃内存缓存，不触碰磁盘。
  @visibleForTesting
  static void debugReset() {
    _generation++;
    _cached = null;
    _loaded = false;
    _reading = null;
  }
}
