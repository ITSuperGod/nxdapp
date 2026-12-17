import 'dart:async';

import 'package:cookie_jar/cookie_jar.dart';

import '../../core/auth/secure_cookie_storage.dart';
import '../../core/config/campus_config.dart';

/// 奥蓝会话专用 Cookie 存储。
///
/// 与统一门户完全隔离：独立的安全存储前缀，只持久化会话 Cookie，
/// 不保存账号、密码或验证码。读写串行化，避免登录与页面请求交叉覆盖。
class AolanCookieStore {
  AolanCookieStore({Storage? storage})
    : _jar = PersistCookieJar(
        persistSession: true,
        ignoreExpires: false,
        storage: storage ?? const SecureCookieStorage(prefix: 'aolan_cookie_'),
      );

  static final _sessionUri = Uri(scheme: 'http', host: CampusHosts.aolan);
  final PersistCookieJar _jar;
  Future<void> _queue = Future<void>.value();

  Future<T> _serialize<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// 交给 Cookie 拦截器的串行化视图。
  CookieJar openJar() => _QueuedAolanJar(this);

  Future<List<Cookie>> loadForRequest(Uri uri) => _serialize(() async {
    try {
      final cookies = await _jar.loadForRequest(uri);
      return cookies
          .where(
            (cookie) =>
                !_isExpired(cookie) &&
                (!cookie.secure || uri.scheme == 'https'),
          )
          .toList(growable: false);
    } catch (_) {
      // 损坏的持久化条目按未登录处理，后续重新登录会覆盖。
      try {
        await _jar.deleteAll();
      } catch (_) {}
      return const [];
    }
  });

  Future<void> saveFromResponse(Uri uri, List<Cookie> cookies) =>
      _serialize(() async {
        try {
          await _jar.saveFromResponse(uri, cookies);
        } catch (_) {}
      });

  Future<void> delete(Uri uri, [bool withDomainSharedCookie = false]) =>
      _serialize(() async {
        try {
          await _jar.delete(uri, withDomainSharedCookie);
        } catch (_) {}
      });

  Future<void> deleteAll() => _serialize(() => _jar.deleteAll());

  /// 本机是否保存有奥蓝站的 Cookie（只表示「可能已登录」，仍需服务端校验）。
  Future<bool> hasCookies() => _serialize(() async {
    try {
      final cookies = await _jar.loadForRequest(_sessionUri);
      return cookies.any((cookie) => !_isExpired(cookie));
    } catch (_) {
      return false;
    }
  });

  /// 退出登录或会话失效时清除全部奥蓝 Cookie。
  Future<void> clear() => _serialize(() async {
    try {
      await _jar.deleteAll();
    } catch (_) {}
  });

  static bool _isExpired(Cookie cookie) {
    final expires = cookie.expires;
    if (expires != null && !expires.isAfter(DateTime.now())) return true;
    final maxAge = cookie.maxAge;
    if (maxAge != null && maxAge <= 0) return true;
    return false;
  }
}

class _QueuedAolanJar implements CookieJar {
  _QueuedAolanJar(this._store);

  final AolanCookieStore _store;

  @override
  final bool ignoreExpires = false;

  @override
  Future<List<Cookie>> loadForRequest(Uri uri) => _store.loadForRequest(uri);

  @override
  Future<void> saveFromResponse(Uri uri, List<Cookie> cookies) =>
      _store.saveFromResponse(uri, cookies);

  @override
  Future<void> delete(Uri uri, [bool withDomainSharedCookie = false]) =>
      _store.delete(uri, withDomainSharedCookie);

  @override
  Future<void> deleteAll() => _store.deleteAll();
}
