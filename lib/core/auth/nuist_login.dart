import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:pointycastle/api.dart';
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/cbc.dart';

import '../config/campus_config.dart';
import 'mfa_fingerprint.dart';
import 'portal_credentials.dart';
import 'portal_exceptions.dart';
import 'portal_http.dart';
import 'portal_sms.dart';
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
    this.deviceFingerprint,
    Random? random,
  }) : _random = random ?? Random.secure();

  final PortalHttp http;

  /// 已保存的凭据。绑定页在用户提交前还没有凭据，可以把这里留空并在
  /// [submit] 时传入。
  final PortalCredentials? credentials;
  final CancelToken? cancelToken;

  /// 学校 CAS 的「可信设备」标识，由 `MfaDevice` 长期保存。
  ///
  /// 为空时本次登录临时生成一个：二次认证仍能通过，只是下次会被当成新设备。
  final String? deviceFingerprint;

  /// 阶段回调，用于给界面显示进度；不含任何凭据信息。
  final void Function(String stage)? onStage;

  final Random _random;

  static final authserverNormal = 'https://${CampusHosts.authserver}';
  static const loginPath = '/authserver/login';
  static const checkNeedCaptchaPath = '/authserver/checkNeedCaptcha.htl';
  static const captchaPath = '/authserver/getCaptcha.htl';
  static const reauthCheckPath = '/authserver/reAuthCheck/reAuthLoginView.do';
  static const reauthSubmitPath = '/authserver/reAuthCheck/reAuthSubmit.do';
  static const reauthDynamicCodePath =
      '/authserver/dynamicCode/getDynamicCodeByReauth.do';
  static const bfpPath = '/authserver/bfp/info';

  /// 学校用这些 `reAuthType` 表示「短信 / 微信 / 邮件等一次性验证码」。
  static const _reauthCodeTypes = {'3', '4', '5', '11', '12', '13', '15'};

  /// `reAuthType` 到发送验证码接口的 `authCodeTypeName` 映射。
  static const _reauthCodeTypeNames = {
    '3': 'reAuthDynamicCodeType',
    '4': 'reAuthWChatDynamicCodeType',
    '5': 'reAuthCpdailyDynamicCodeType',
    '11': 'reAuthEmailDynamicCodeType',
    '12': 'reAuthDingTalkDynamicCodeType',
    '13': 'reAuthWeLinkDynamicCodeType',
    '15': 'reAuthWeChatServiceDynamicCodeType',
  };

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

  /// 当前登录针对的业务服务；二次认证结束后要用它重新取票。
  String? _service;

  // 二次认证（多因子）页面的短期状态。
  String? _reauthBase;
  String? _reauthService;
  String? _reauthType;
  String? _reauthUser;
  String? _reauthSalt;
  String? _reauthMultifactor;
  String? _reauthPageUrl;
  String? _reauthPhone;
  bool _smsSent = false;

  /// 本次登录是否已经让服务端认出这台设备（上报指纹成功）。
  ///
  /// 只有认得出设备时 `skipTmpReAuth=true`（信任此设备）才会生效；否则服务端
  /// 会保留 TGT 的待二次认证锁定态，表现为「验证成功」后又跳回二次认证页。
  bool _trustedDevice = false;
  bool _deviceFingerprintTried = false;
  String? _deviceFingerprint;

  /// 最近一次提交登录用的凭据；密码型二次认证需要重新加密提交。
  PortalCredentials? _pendingCredentials;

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
    _service = service;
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
    if (_isReauthLanding(landed)) {
      final target = await _completeReauth(
        response,
        landed,
        service,
        followServiceRedirects,
      );
      onStage?.call('sso_reused');
      return target;
    }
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
    await _prepareTrustedDevice(loginUrl);
    return null;
  }

  /// 复刻浏览器 `common-header.js`：登录页出现后先向认证服务上报设备指纹。
  ///
  /// 二次认证里的 `skipTmpReAuth=true`（信任此设备）只有服务端认得出这台设备时
  /// 才会生效。必须在拿到登录表单之后再调用：`bfp/info` 会顺带清掉 CASTGC，此时
  /// 本来就没有可用票根；反过来在 SSO 复用前调用会直接把已登录状态踢掉。
  Future<void> _prepareTrustedDevice(String loginUrl) async {
    if (_deviceFingerprintTried) return;
    _deviceFingerprintTried = true;
    final base = _base ?? authserverNormal;
    final fingerprint = _deviceFingerprint ??= _resolveDeviceFingerprint();
    final uri = Uri.parse('$base$bfpPath').replace(
      queryParameters: {
        'bfp': fingerprint,
        '_': '${DateTime.now().millisecondsSinceEpoch}',
      },
    );
    try {
      final response = await http.get(
        uri,
        cancelToken: cancelToken,
        headers: {
          'Accept': 'application/json, text/plain, */*',
          'Referer': loginUrl,
          'X-Requested-With': 'XMLHttpRequest',
        },
      );
      _trustedDevice = response.statusCode == 200;
      portalLog(
        'authentication.device_fingerprint',
        fields: {
          'outcome': _trustedDevice ? 'registered' : 'rejected',
          'details': {'status_code': response.statusCode},
        },
      );
    } catch (error, stackTrace) {
      _trustedDevice = false;
      portalLog(
        'authentication.device_fingerprint',
        fields: const {'outcome': 'failed'},
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  String _resolveDeviceFingerprint() {
    if (deviceFingerprint case final provided?) {
      if (normalizeDeviceFingerprint(provided) case final normalized?) {
        return normalized;
      }
    }
    return generateDeviceFingerprint(_random);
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
    final uri = Uri.parse('$resolvedBase$checkNeedCaptchaPath')
        .replace(queryParameters: {'username': resolvedCredentials.studentId});
    final response = await http.get(
      uri,
      cancelToken: cancelToken,
      headers: {'Accept': 'application/json, text/plain, */*'},
    );
    if (response.statusCode != 200) return true;
    try {
      final body = jsonDecode('${response.data}');
      return body is Map && body['isNeed'] == true;
    } catch (error, stackTrace) {
      portalLog(
        'authentication.captcha_probe_invalid',
        fields: {'status_code': response.statusCode},
        error: error,
        stackTrace: stackTrace,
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
    _pendingCredentials = resolved;
    if (followServiceRedirects != null) {
      _followServiceRedirects = followServiceRedirects;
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
      final (landedResponse, landed) = await _followRedirects(
        response,
        loginUrl,
        followServiceRedirects:
            followServiceRedirects ?? _followServiceRedirects,
      );
      if (_isReauthLanding(landed)) {
        final target = await _completeReauth(
          landedResponse,
          landed,
          _service ?? '',
          followServiceRedirects ?? _followServiceRedirects,
        );
        onStage?.call('done');
        return target;
      }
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

  // ==================== 二次认证（多因子） ====================

  /// 二次认证已经发出验证码后，用用户输入的验证码完成认证。
  ///
  /// 成功后返回业务服务落地地址；验证码错误会再抛一次 [PortalSmsRequired]，
  /// 让调用方继续询问用户。
  Future<String> submitSmsCode(String code) async {
    if (_reauthType == null) {
      throw StateError('当前没有等待二次认证的登录流程');
    }
    final trimmed = code.trim();
    if (trimmed.isEmpty) {
      throw PortalSmsRequired(
        PortalSmsChallenge(phone: _reauthPhone, message: '请输入验证码'),
      );
    }
    return _submitReauth(code: trimmed);
  }

  static bool _isReauthLanding(String url) =>
      Uri.tryParse(url)?.path == reauthCheckPath;

  /// 处理多因子认证页：能自动完成的直接完成，需要用户输入的抛出
  /// [PortalSmsRequired]，让等待时间不计入网络超时。
  Future<String> _completeReauth(
    Response<dynamic> response,
    String landed,
    String service,
    bool followServiceRedirects,
  ) async {
    onStage?.call('reauth_check');
    final html = _unescapeHtml('${response.data}');
    final type = _reauthParam(html, 'reAuthType')?.trim() ?? '';
    final pageService = _decodeJsString(
      _reauthParam(html, 'service') ?? service,
    );
    final user = _decodeJsString(_reauthParam(html, 'reAuthUserId') ?? '');
    final salt = _decodeJsString(_reauthParam(html, 'pwdEncryptSalt') ?? '');
    final multifactor = _decodeJsString(
      _reauthParam(html, 'isMultifactor') ?? 'true',
    );
    _reauthBase = _base ?? authserverNormal;
    _reauthService = pageService.isEmpty ? service : pageService;
    _reauthType = type;
    _reauthUser = user.isEmpty ? _pendingCredentials?.studentId : user;
    _reauthSalt = salt;
    _reauthMultifactor = multifactor;
    _reauthPageUrl = landed;
    _followServiceRedirects = followServiceRedirects;
    _smsSent = false;
    _reauthPhone = null;
    portalLog(
      'authentication.reauth_required',
      fields: {
        'details': {'reauth_type': type},
      },
    );

    if (type.isEmpty) {
      // 页面没有给出类型，按最普通的密码二次认证处理。
      return _submitReauth(password: _encryptedPendingPassword());
    }
    if (type == '2' || type == '7') {
      return _submitReauth(password: _encryptedPendingPassword());
    }
    if (_reauthCodeTypes.contains(type)) {
      await _sendReauthCode(type);
      throw PortalSmsRequired(PortalSmsChallenge(phone: _reauthPhone));
    }
    if (type == '10') {
      throw const PortalSmsRequired(
        PortalSmsChallenge(message: '请输入身份验证器中的 6 位动态码'),
      );
    }
    throw PortalLoginError(
      '学校要求使用其他方式完成二次认证，请在统一身份认证中改用短信验证码后重试',
      code: 'reauth_unsupported',
      stage: 'cas.reauth',
      context: {'reauth_type': type},
    );
  }

  String _encryptedPendingPassword() {
    final resolved = _pendingCredentials ?? credentials;
    if (resolved == null) {
      throw const PortalLoginError(
        '学校要求再次验证密码，请重新登录',
        code: 'reauth_password_unavailable',
        stage: 'cas.reauth',
      );
    }
    return encryptPassword(
      resolved.password,
      _reauthSalt ?? '',
      random: _random,
    );
  }

  /// 请学校把一次性验证码发到手机/邮箱等。
  Future<void> _sendReauthCode(String type) async {
    if (_smsSent) return;
    final base = _reauthBase ?? authserverNormal;
    onStage?.call('reauth_sending');
    final response = await http.post(
      Uri.parse('$base$reauthDynamicCodePath'),
      cancelToken: cancelToken,
      data: {
        'userName': _reauthUser ?? '',
        'authCodeTypeName':
            _reauthCodeTypeNames[type] ?? 'reAuthDynamicCodeType',
      },
      headers: {
        'Accept': 'application/json, text/plain, */*',
        'Origin': _httpOrigin(base),
        'Referer': ?_reauthPageUrl,
        'X-Requested-With': 'XMLHttpRequest',
      },
      contentType: Headers.formUrlEncodedContentType,
    );
    final body = _tryDecodeJson(response.data);
    final result = body is Map ? '${body['res'] ?? ''}' : '';
    final rawMessage = body is Map
        ? '${body['returnMessage'] ?? ''}'.trim()
        : '';
    _smsSent = true;
    _reauthPhone = body is Map ? _safePhone('${body['mobile'] ?? ''}') : null;
    portalLog(
      'authentication.reauth_code_sent',
      fields: {'outcome': result.isEmpty ? 'unknown' : result},
    );
    const accepted = {
      'success',
      'wechat_success',
      'cpdaily_success',
      'other_success',
      'code_time_fail',
    };
    if (!accepted.contains(result)) {
      throw PortalLoginError(
        isSafeUserMessage(rawMessage, maxLength: 60)
            ? rawMessage
            : '验证码发送失败，请稍后重试',
        code: 'reauth_send_rejected',
        stage: 'cas.reauth',
      );
    }
  }

  Future<String> _submitReauth({String password = '', String? code}) async {
    final base = _reauthBase ?? authserverNormal;
    final type = _reauthType ?? '';
    onStage?.call('reauth_submitting');
    final response = await http.post(
      Uri.parse('$base$reauthSubmitPath'),
      cancelToken: cancelToken,
      data: {
        'service': _reauthService ?? _service ?? '',
        'reAuthType': type,
        'isMultifactor': _reauthMultifactor ?? 'true',
        'password': password,
        'dynamicCode': code != null && type != '10' ? code : '',
        'uuid': '',
        'answer1': '',
        'answer2': '',
        'otpCode': type == '10' ? (code ?? '') : '',
        // 信任当前设备，避免每次后台重登都要用户再输一次验证码；设备认不出来
        // 时只能按「仅本次」提交，否则服务端不会解锁 TGT。
        'skipTmpReAuth': _trustedDevice ? 'true' : 'false',
      },
      headers: {
        'Accept': 'application/json, text/plain, */*',
        'Origin': _httpOrigin(base),
        'Referer': ?_reauthPageUrl,
        'X-Requested-With': 'XMLHttpRequest',
      },
      contentType: Headers.formUrlEncodedContentType,
    );
    final body = _tryDecodeJson(response.data);
    final result = body is Map ? '${body['code'] ?? ''}' : '';
    if (result == 'reAuth_failed' || result == 'reAuth_unauthorized') {
      final raw = body is Map ? '${body['msg'] ?? ''}'.trim() : '';
      portalLog('authentication.reauth_rejected', fields: {'outcome': result});
      if (code != null) {
        throw PortalSmsRequired(
          PortalSmsChallenge(
            phone: _reauthPhone,
            message: isSafeUserMessage(raw, maxLength: 60)
                ? raw
                : '验证码错误，请重新输入',
          ),
        );
      }
      throw PortalCredentialError(
        isSafeUserMessage(raw, maxLength: 60) ? raw : '密码错误，请重新登录',
        code: 'reauth_password_rejected',
        stage: 'cas.reauth',
      );
    }
    portalLog(
      'authentication.reauth_passed',
      fields: {
        'outcome': result.isEmpty ? 'unknown' : result,
        'details': {'trust_device': _trustedDevice},
      },
    );
    return _finishReauth();
  }

  /// 二次认证通过后重新访问登录入口，取得业务服务票据。
  Future<String> _finishReauth() async {
    final base = _reauthBase ?? _base ?? authserverNormal;
    final loginUrl = loginUrlFor(base, _reauthService ?? _service ?? '');
    onStage?.call('reauth_ticket');
    final (_, landed) = await _followRedirects(
      await http.get(
        Uri.parse(loginUrl),
        cancelToken: cancelToken,
        headers: {'Accept': 'text/html,application/xhtml+xml'},
      ),
      loginUrl,
      followServiceRedirects: _followServiceRedirects,
    );
    if (_isReauthLanding(landed)) {
      portalLog(
        'authentication.reauth_loop',
        fields: {
          'stage': 'cas.reauth',
          'details': {'trust_device': _trustedDevice},
        },
      );
      throw const PortalLoginError(
        '二次认证未通过，请稍后重试',
        code: 'reauth_loop',
        stage: 'cas.reauth',
      );
    }
    if (landed.contains(loginPath)) {
      throw const PortalLoginError(
        '二次认证后仍未登录成功，请稍后重试',
        code: 'reauth_returned_to_login',
        stage: 'cas.reauth',
      );
    }
    return landed;
  }

  /// 从二次认证页的 `var reAuthParams = { ... }` 里取一个字符串字段。
  static String? _reauthParam(String html, String name) {
    final quoted = RegExp(
      '"${RegExp.escape(name)}"\\s*:\\s*"((?:[^"\\\\]|\\\\.)*)"',
    );
    final match = quoted.firstMatch(html);
    if (match != null) return match.group(1);
    // 少数布尔/数字字段是裸值，例如 `"isMultifactor":true`。
    final bare = RegExp('"${RegExp.escape(name)}"\\s*:\\s*([^,}\\s]+)');
    return bare.firstMatch(html)?.group(1);
  }

  /// 还原 JS 字符串里的 `\/`、`\uXXXX` 等转义。
  static String _decodeJsString(String input) {
    try {
      return jsonDecode('"$input"') as String;
    } catch (_) {
      return input.replaceAll(r'\/', '/');
    }
  }

  static Object? _tryDecodeJson(Object? data) {
    if (data == null) return null;
    if (data is Map || data is List) return data;
    final text = '$data'.trim();
    if (text.isEmpty) return null;
    try {
      return jsonDecode(text);
    } catch (_) {
      return null;
    }
  }

  /// 服务端返回的号码已脱敏；只接受短小的号码样式，避免把异常文案带进弹窗。
  static String? _safePhone(String raw) {
    final text = raw.trim();
    if (text.isEmpty || text.length > 24) return null;
    return RegExp(r'^[0-9*+\- ]+$').hasMatch(text) ? text : null;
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
    } catch (error, stackTrace) {
      portalLog(
        'authentication.password_encrypt_failed',
        fields: const {'outcome': 'plaintext_fallback'},
        error: error,
        stackTrace: stackTrace,
        secretContext: true,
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
  static PortalException classifyFailure(String? message, {int? statusCode}) {
    final text = message?.trim() ?? '';
    final safe = safeServerMessage(message);
    final context = <String, Object?>{'status_code': statusCode};
    if (text.contains('验证码') || text.contains('动态码') || text.contains('图形')) {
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
