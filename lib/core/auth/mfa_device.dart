import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../logging/app_log.dart';
import 'mfa_fingerprint.dart';

/// 统一身份认证的「可信设备」指纹。
///
/// 学校 CAS 用 Cookie `MULTIFACTOR_BROWSER_FINGERPRINT` 识别设备：登录页加载后
/// 由 `common-header.js` 把指纹上报给 `/authserver/bfp/info`，二次认证勾选
/// 「信任此设备」时才会真正记住这台设备。指纹必须长期稳定，换一个值就等于换了
/// 一台新设备，学校会重新要求二次认证。
class MfaDevice {
  MfaDevice._();

  static final _log = AppLog.logger('core.auth.mfa_device');
  static const _key = 'portal_mfa_device_fingerprint';
  static const _storage = FlutterSecureStorage();

  static String? _cached;

  /// 取设备指纹：优先安全存储里的旧值，没有就生成并保存。
  ///
  /// 存储不可用时退化成进程内固定值：二次认证仍能完成，只是下次启动会被学校
  /// 当成新设备，重新要求验证。
  static Future<String> fingerprint() async {
    if (_cached case final cached?) return cached;
    try {
      final stored = await _storage.read(key: _key);
      if (stored != null && normalizeDeviceFingerprint(stored) != null) {
        return _cached = normalizeDeviceFingerprint(stored)!;
      }
    } catch (error, stackTrace) {
      _log.warning(
        'read_failed',
        error: error,
        stackTrace: stackTrace,
        fields: const {'stage': 'mfa.device.read', 'outcome': 'generate_new'},
      );
    }
    final created = generateDeviceFingerprint();
    try {
      await _storage.write(key: _key, value: created);
    } catch (error, stackTrace) {
      _log.warning(
        'write_failed',
        error: error,
        stackTrace: stackTrace,
        fields: const {'stage': 'mfa.device.write', 'outcome': 'memory_only'},
      );
    }
    return _cached = created;
  }
}
