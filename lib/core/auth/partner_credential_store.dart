import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../logging/app_log.dart';
import 'portal_credentials.dart';

/// 情侣课表里 TA 的门户凭据（学号 + 可选密码）。
///
/// 与 [PortalCredentialStore] 分开存放：解绑情侣课表时只能删掉这一份，不能碰
/// 用户自己的账号。密码是否落盘由绑定页的勾选决定；不勾选时只在本进程内存里
/// 保留到下次冷启动。
class PartnerCredentialStore {
  PartnerCredentialStore._();
  static final _log = AppLog.logger('core.auth.partner_credential_store');

  static const _key = 'xingli_partner_credentials';

  static const _storage = FlutterSecureStorage();

  static PortalCredentials? _memory;
  static PortalCredentials? _cached;
  static bool _loaded = false;
  static Future<PortalCredentials?>? _reading;

  /// 供 [CasSession] 在需要账号密码登录时调用；没有可用密码时返回 null。
  static Future<PortalCredentials?> read() {
    if (_memory case final memory? when memory.password.isNotEmpty) {
      return Future.value(memory);
    }
    if (_loaded) return Future.value(_cached);
    return _reading ??= _read().whenComplete(() => _reading = null);
  }

  static Future<PortalCredentials?> _read() async {
    try {
      final raw = await _storage.read(key: _key);
      final parsed = raw == null || raw.isEmpty
          ? null
          : PortalCredentials.tryParse(jsonDecode(raw));
      final usable = parsed != null && parsed.password.isNotEmpty
          ? parsed
          : null;
      _cached = usable;
      _loaded = true;
      return usable;
    } catch (error, stackTrace) {
      _log.warning('read_failed', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  /// 已保存的学号；没绑定过返回 null。只用于界面显示，不含密码。
  static Future<String?> readStudentId() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final id = decoded['studentId'];
      return id is String && id.trim().isNotEmpty ? id.trim() : null;
    } catch (_) {
      return null;
    }
  }

  /// 保存 TA 的凭据。
  ///
  /// [persistPassword] 为 false 时只把学号写盘，密码留在内存到下次启动；这样
  /// 本次运行内还能自动续期，重启后必须重新登录。
  static Future<void> save(
    PortalCredentials credentials, {
    bool persistPassword = true,
  }) async {
    _memory = credentials;
    _cached = persistPassword ? credentials : null;
    _loaded = true;
    try {
      await _storage.write(
        key: _key,
        value: jsonEncode({
          'schemaVersion': 1,
          'studentId': credentials.studentId,
          if (persistPassword) 'password': credentials.password,
          'savedAt': credentials.savedAt.toIso8601String(),
        }),
      );
      _log.info(
        'save.completed',
        fields: {'persist_password': persistPassword},
      );
    } catch (error, stackTrace) {
      _log.error('save.failed', error: error, stackTrace: stackTrace);
      rethrow;
    }
  }

  static Future<void> delete() async {
    _memory = null;
    _cached = null;
    _loaded = true;
    try {
      await _storage.delete(key: _key);
      _log.info('delete.completed');
    } catch (error, stackTrace) {
      _log.error('delete.failed', error: error, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// 测试用：只丢弃内存缓存，不碰磁盘。
  @visibleForTesting
  static void debugReset() {
    _memory = null;
    _cached = null;
    _loaded = false;
    _reading = null;
  }
}
