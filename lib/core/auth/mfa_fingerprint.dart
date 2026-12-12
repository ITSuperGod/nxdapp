/// 统一身份认证「可信设备」指纹的格式与生成。
///
/// 学校 CAS 只把指纹当字符串比对：浏览器 `common-header.js` 生成 32 位大写
/// 十六进制并上报给 `/authserver/bfp/info`，服务端种下
/// `MULTIFACTOR_BROWSER_FINGERPRINT`。必须是同一个值，学校才会把设备认成
/// 上次那台；格式或大小写变了就等于换了设备。
library;

import 'dart:math';

const _hexDigits = '0123456789ABCDEF';

final _pattern = RegExp(r'^[0-9A-F]{32}$');

/// 是否是合法的设备指纹（32 位大写十六进制）。
bool isDeviceFingerprint(String value) => _pattern.hasMatch(value);

/// 把外部来源的值归一成合法指纹；无法识别时返回 null。
String? normalizeDeviceFingerprint(String value) {
  final normalized = value.trim().toUpperCase();
  return isDeviceFingerprint(normalized) ? normalized : null;
}

/// 生成一个新的设备指纹。
String generateDeviceFingerprint([Random? random]) {
  final rng = random ?? Random.secure();
  return List.generate(32, (_) => _hexDigits[rng.nextInt(16)]).join();
}
