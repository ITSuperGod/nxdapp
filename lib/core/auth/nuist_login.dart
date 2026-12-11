import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:pointycastle/api.dart';
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/cbc.dart';

import '../config/campus_config.dart';
import 'portal_credentials.dart';
import 'portal_exceptions.dart';
import 'portal_http.dart';
import 'safe_message.dart';

/// 统一身份认证的 CAS 学号密码登录流程。
///
/// 纯网络层，不启动 WebView：打开登录页拿 `execution` / `pwdEncryptSalt`，
/// 按门户 `encrypt.js` 的规则加密密码，提交表单并跟随 302。会话状态全在
/// 调用方传入的 [PortalHttp] 所持的 dio 上（Cookie 由其 CookieManager 拦截器
/// 保管），本类自身只保存一次登录页的短期表单令牌。
///
/// 学校门户对任何非空学号都要求图形验证码，因此这里把「打开页面、取验证码、
/// 提交」拆成独立步骤，让 UI 和后台重登流程可以各自决定何时向用户要验证码。
class NuistLogin {
  NuistLogin({
    required this.http,
    this.credentials,
    this.onStage,
    this.cancelToken,
    Random? random,
  }) : _random = random ?? Random.secure();

  final PortalHttp http;

  /// 已保存的凭据。绑定页在用户提交前还没有凭据，可以把这里留空并在
  /// [submit] 时传入。
  final PortalCredentials? credentials;
  final CancelToken? cancelToken;

  /// 阶段回调，用于给界面显示进度；不含任何凭据信息。
  final void Function(String stage)? onStage;

  final Random _random;

  static final authserverNormal = 'https://${CampusHosts.authserver}';
  static const loginPath = '/authserver/login';
  static const checkNeedCaptchaPath = '/authserver/checkNeedCaptcha.htl';
  static const captchaPath = '/authserver/getCaptcha.htl';

  static const userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:155.0) '
      'Gecko/20100101 Firefox/155.0';

  /// 门户 `encrypt.js` 里 `randomString` 使用的字符集，必须逐字一致。
  static const _saltChars = 'ABCDEFGHJKMNPQRSTWXYZabcdefhijkmnprstwxyz2345678';

  String? _base;
  String? _loginUrl;
  String? _execution;
  String? _salt;
  bool _followServiceRedirects = true;

  /// 打开登录页。返回非空表示 CAS 票根仍然有效，服务端直接把我们送到了目标
  /// 服务，不需要账号密码；返回空表示拿到登录表单，可以继续取验证码并提交。
  Future<String?> open(
    String service, {
    String? base,
    bool followServiceRedirects = true,
  }) async {
    final resolvedBase = base ?? authserverNormal;
    final loginUrl = loginUrlFor(resolvedBase, service);
    _base = resolvedBase;
    _loginUrl = loginUrl;
    _followServiceRedirects = followServiceRedirects;
    onStage?.call('opening');

    final (response, landed) = await _followRedirects(
      await http.get(
        Uri.parse(loginUrl),
        cancelToken: cancelToken,
        headers: {'Accept': 'text/html,application/xhtml+xml'},
      ),
      loginUrl,
      followServiceRedirects: followServiceRedirects,
    );
    if (!landed.contains(loginPath)) {
      onStage?.call('sso_reused');
      return landed;
    }

    final html = _unescapeHtml('${response.data}');
    final page = parseLoginPage(html);
    if (response.statusCode != 200 || page == null) {
      portalLog(
        'authentication.login_form_missing',
        fields: {'status_code': response.statusCode},
      );
      throw PortalLoginError(
        '门户未返回正常登录页面，请稍后再试',
        code: page == null
            ? 'login_form_missing'
            : 'login_page_status_rejected',
        stage: 'cas.opening',
        context: {
          'status_code': response.statusCode,
          'details': {'execution_present': page != null},
        },
      );
    }
    _execution = page.execution;
    _salt = page.salt;
    return null;
  }

  /// 询问服务端该学号是否需要图形验证码。
  ///
  /// 判断不出来时按「需要」处理：多问用户一次验证码，也比直接提交失败、让
  /// 用户看到一条含混的登录错误要好。
  Future<bool> checkNeedCaptcha({
    String? base,
    PortalCredentials? credentials,
  }) async {
    final resolvedCredentials = credentials ?? this.credentials;
    if (resolvedCredentials == null) return true;
    final resolvedBase = base ?? _base ?? authserverNormal;
    final uri = Uri.parse(
      '$resolvedBase$checkNeedCaptchaPath',
    ).replace(queryParameters: {'username': resolvedCredentials.studentId});
    final response = await http.get(
      uri,
      cancelToken: cancelToken,
      headers: {'Accept': 'application/json, text/plain, */*'},
    );
    if (response.statusCode != 200) return true;
    try {
      final body = jsonDecode('${response.data}');
      return body is Map && body['isNeed'] == true;
    } catch (error) {
      portalLog(
        'authentication.captcha_probe_invalid',
        fields: {'status_code': response.statusCode},
      );
      return true;
    }
  }

  /// 取一张新的验证码图片。图片与当前 Cookie 会话绑定，必须和 [submit] 使用
  /// 同一个 [http]。
  Future<Uint8List> fetchCaptcha({String? base}) async {
    final resolvedBase = base ?? _base ?? authserverNormal;
    final uri = Uri.parse('$resolvedBase$captchaPath').replace(
      queryParameters: {'_': '${DateTime.now().millisecondsSinceEpoch}'},
    );
    final response = await http.get(
      uri,
      cancelToken: cancelToken,
      responseType: ResponseType.bytes,
      headers: {'Accept': 'image/jpeg,image/*'},
    );
    final data = response.data;
    final bytes = switch (data) {
      Uint8List value => value,
      List<int> value => Uint8List.fromList(value),
      _ => null,
    };
    if (response.statusCode != 200 || bytes == null || bytes.isEmpty) {
      throw PortalLoginError(
        '验证码加载失败，请重试',
        code: 'captcha_image_failed',
        stage: 'cas.captcha',
        context: {'status_code': response.statusCode},
      );
    }
    return bytes;
  }

  /// 提交登录。必须先调用 [open]。
  ///
  /// [credentials] 为空时使用构造时传入的凭据；两者都没有说明调用顺序有误。
  /// 验证码错误时抛 [PortalCaptchaError]，同时已经把失败页里的新 `execution`
  /// 和盐刷新到本对象，下一次 [fetchCaptcha] / [submit] 会直接使用新令牌。
  Future<String> submit({
    PortalCredentials? credentials,
    String? captcha,
    bool? followServiceRedirects,
  }) async {
    final resolved = credentials ?? this.credentials;
    if (resolved == null) {
      throw StateError('提交登录前必须提供账号密码');
    }
    final loginUrl = _loginUrl;
    final execution = _execution;
    if (loginUrl == null || execution == null) {
      throw StateError('提交登录前必须先调用 open');
    }
    final password = encryptPassword(
      resolved.password,
      _salt ?? '',
      random: _random,
    );
    onStage?.call('submitting');
    final response = await http.post(
      Uri.parse(loginUrl),
      cancelToken: cancelToken,
      data: {
        '_eventId': 'submit',
        'username': resolved.studentId,
        'password': password,
        if (captcha != null && captcha.trim().isNotEmpty)
          'captcha': captcha.trim(),
        'rememberMe': 'true',
        'cllt': 'userNameLogin',
        'dllt': 'generalLogin',
        'lt': '',
        'execution': execution,
        'rmShown': '1',
      },
      headers: {
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Origin': _httpOrigin(_base ?? authserverNormal),
        'Referer': loginUrl,
        'Upgrade-Insecure-Requests': '1',
      },
      contentType: Headers.formUrlEncodedContentType,
    );

    if (PortalHttp.isRedirect(response.statusCode)) {
      final (_, landed) = await _followRedirects(
        response,
        loginUrl,
        followServiceRedirects:
            followServiceRedirects ?? _followServiceRedirects,
      );
      if (landed.contains(loginPath)) {
        throw const PortalLoginError(
          '登录后又跳回认证页，请稍后重试',
          code: 'returned_to_login',
          stage: 'cas.redirect',
        );
      }
      onStage?.call('done');
      return landed;
    }

    final html = _unescapeHtml('${response.data}');
    // 失败页会带新的 execution 和盐，刷新后下次提交才不会撞上「会话失效」。
    final page = parseLoginPage(html);
    if (page != null) {
      _execution = page.execution;
      _salt = page.salt;
    }
    final message = parseErrorMessage(html);
    portalLog(
      'authentication.login_rejected',
      fields: {
        'status_code': response.statusCode,
        'details': {'message_present': message != null},
      },
    );
    throw classifyFailure(message, statusCode: response.statusCode);
  }

  // ==================== 表单与加密 ====================

  /// 按 `encrypt.js` 的规则加密密码：64 个随机字符 + 明文，AES-128-CBC/PKCS7，
  /// key 为页面下发的盐（UTF-8），iv 为 16 个随机字符，最后 Base64。
  ///
  /// 盐为空或长度不合法时与服务端脚本的降级行为一致，直接返回明文。
  @visibleForTesting
  static String encryptPassword(
    String password,
    String salt, {
    Random? random,
  }) {
    if (salt.isEmpty) return password;
    final key = utf8.encode(salt);
    if (key.length != 16) return password;
    try {
      final rng = random ?? Random.secure();
      final plain = utf8.encode('${_randomString(64, rng)}$password');
      final padding = 16 - plain.length % 16;
      final padded = Uint8List.fromList([
        ...plain,
        ...List<int>.filled(padding, padding),
      ]);
      final cipher = CBCBlockCipher(AESEngine())
        ..init(
          true,
          ParametersWithIV(
            KeyParameter(Uint8List.fromList(key)),
            Uint8List.fromList(utf8.encode(_randomString(16, rng))),
          ),
        );
      final encrypted = Uint8List(padded.length);
      for (var offset = 0; offset < padded.length; offset += 16) {
        cipher.processBlock(padded, offset, encrypted, offset);
      }
      return base64.encode(encrypted);
    } catch (error) {
      portalLog(
        'authentication.password_encrypt_failed',
        fields: {'outcome': 'plaintext_fallback'},
      );
      return password;
    }
  }

  static String _randomString(int length, Random random) {
    final buffer = StringBuffer();
    for (var i = 0; i < length; i++) {
      buffer.write(_saltChars[random.nextInt(_saltChars.length)]);
    }
    return buffer.toString();
  }

  /// 从失败页里取 `#showErrorTip` 的文案；取不到或含危险字符时返回 null。
  @visibleForTesting
  static String? parseErrorMessage(String html) {
    final match = RegExp(
      r'''<span[^>]*id=["']showErrorTip["'][^>]*>(.*?)</span>''',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(html);
    if (match == null) return null;
    final text = _unescapeHtml(
      match.group(1)!.replaceAll(RegExp(r'<[^>]+>'), ' '),
    ).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty || !isSafeUserMessage(text)) return null;
    return text;
  }

  /// 把登录失败页归类成 UI 能分别处理的异常。
  @visibleForTesting
  static PortalException classifyFailure(
    String? message, {
    int? statusCode,
  }) {
    final text = message?.trim() ?? '';
    final safe = safeServerMessage(message);
    final context = <String, Object?>{'status_code': statusCode};
    if (text.contains('验证码') ||
        text.contains('动态码') ||
        text.contains('图形')) {
      return PortalCaptchaError(
        safe,
        stage: 'cas.submitting',
        context: context,
      );
    }
    if (text.contains('密码') ||
        text.contains('用户名') ||
        text.contains('账号') ||
        text.contains('学号') ||
        text.contains('锁定') ||
        text.contains('不存在')) {
      return PortalCredentialError(
        safe,
        code: 'credentials_rejected',
        stage: 'cas.submitting',
        context: context,
      );
    }
    return PortalLoginError(
      safe,
      code: 'cas_login_rejected',
      stage: 'cas.submitting',
      context: context,
    );
  }

  // ==================== 跳转与解析 ====================

  Future<(Response<dynamic>, String)> _followRedirects(
    Response<dynamic> response,
    String loginUrl, {
    required bool followServiceRedirects,
  }) async {
    var current = response;
    final auth = Uri.parse(loginUrl);
    for (var hop = 0; hop < PortalHttp.maxRedirects; hop++) {
      if (!PortalHttp.isRedirect(current.statusCode)) {
        return (current, current.realUri.toString());
      }
      final location = current.headers.value('location');
      if (location == null || location.isEmpty) {
        throw PortalLoginError(
          '登录跳转缺少 Location',
          code: 'redirect_location_missing',
          stage: 'cas.redirect',
          context: {
            'status_code': current.statusCode,
            'details': {'hop': hop},
          },
        );
      }
      final target = current.realUri.resolve(location);
      if (!followServiceRedirects &&
          (target.host != auth.host ||
              !target.path.startsWith('/authserver/'))) {
        return (current, target.toString());
      }
      current = await http.get(target, cancelToken: cancelToken);
    }
    throw const PortalLoginError(
      '登录重定向次数过多，请稍后再试',
      code: 'redirect_limit_exceeded',
      stage: 'cas.redirect',
      context: {
        'details': {'max_hops': PortalHttp.maxRedirects},
      },
    );
  }

  /// 从登录页里取表单令牌：`execution` 必填，`pwdEncryptSalt` 可能缺失。
  @visibleForTesting
  static ({String execution, String salt})? parseLoginPage(String html) {
    final execution = RegExp(
      r'''name=["']execution["'][^>]*value=["']([^"']+)''',
      caseSensitive: false,
    ).firstMatch(html)?.group(1);
    if (execution == null) return null;
    final salt = RegExp(
      r'''id=["']pwdEncryptSalt["'][^>]*value=["']([^"']*)''',
      caseSensitive: false,
    ).firstMatch(html)?.group(1);
    return (execution: execution, salt: salt ?? '');
  }

  /// 复刻 Python 的 quote(service, safe=':/')：CAS 用字符串精确匹配校验
  /// service，编码形式变了可能导致 ticket 验证失败。
  @visibleForTesting
  static String loginUrlFor(String base, String service) {
    if (service.isEmpty) return '$base$loginPath';
    final encoded = Uri.encodeComponent(service)
        .replaceAll('%3A', ':')
        .replaceAll('%2F', '/');
    return '$base$loginPath?service=$encoded';
  }

  static String _httpOrigin(String base) {
    final uri = Uri.parse(base);
    return '${uri.scheme}://${uri.authority}';
  }

  /// 反转义登录页里的 HTML 实体，覆盖 execution / salt 和错误文案会出现的几种。
  static String _unescapeHtml(String input) => input
      .replaceAllMapped(
        RegExp(r'&#x([0-9a-fA-F]+);'),
        (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
      )
      .replaceAllMapped(
        RegExp(r'&#(\d+);'),
        (m) => String.fromCharCode(int.parse(m.group(1)!)),
      )
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&');
}
