import 'dart:async';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';

import '../config/campus_config.dart';
import '../network/vpn_log.dart';
import 'aia_trust.dart';
import 'mfa_device.dart';
import 'nuist_login.dart';
import 'portal_captcha.dart';
import 'portal_cookie_manager.dart';
import 'portal_cookie_store.dart';
import 'portal_credential_store.dart';
import 'portal_credentials.dart';
import 'portal_exceptions.dart';
import 'portal_http.dart';
import 'portal_sms.dart';

/// CAS 返回的业务票据地址，以及是否复用了旧 CASTGC。
class CasAuthenticationResult {
  const CasAuthenticationResult({
    required this.landingUri,
    this.ssoReused = false,
  });
  final Uri landingUri;
  final bool ssoReused;
}

/// 串行访问认证服务器，取得 ST 后释放锁，业务落地由调用方完成。
class CasSession {
  CasSession({
    PortalCookieStore? cookies,
    Future<PortalCredentials?> Function()? readCredential,
    Future<String?> Function()? readDeviceFingerprint,
    this.createHttp,
    this.authenticationTimeout = const Duration(seconds: 40),
    Future<String?> Function(PortalCaptchaChallenge challenge)? captchaPrompt,
    Future<String?> Function(PortalSmsChallenge challenge)? smsPrompt,
  }) : cookies = cookies ?? PortalCookieStore.instance,
       _readCredential = readCredential ?? PortalCredentialStore.read,
       _readDeviceFingerprint = readDeviceFingerprint ?? _noDeviceFingerprint,
       _captchaPrompt = captchaPrompt ?? PortalCaptchaGate.instance.request,
       _smsPrompt = smsPrompt ?? PortalSmsGate.instance.request;

  static final instance = CasSession(
    readDeviceFingerprint: MfaDevice.fingerprint,
  );
  final PortalCookieStore cookies;
  final Future<PortalCredentials?> Function() _readCredential;

  /// 可信设备指纹来源；为空表示本次登录临时生成一个。
  final Future<String?> Function() _readDeviceFingerprint;

  static Future<String?> _noDeviceFingerprint() async => null;
  final Future<String?> Function(PortalCaptchaChallenge challenge)
  _captchaPrompt;
  final Future<String?> Function(PortalSmsChallenge challenge) _smsPrompt;
  final Duration authenticationTimeout;
  final PortalHttp Function(CookieJar jar)? createHttp;
  final credentialError = ValueNotifier<PortalCredentialError?>(null);
  final Set<CancelToken> _active = {};
  int _accountGeneration = 0;
  PortalHttp? _client;
  int? _clientGeneration;
  Future<void> _queue = Future.value();

  /// 验证码输错后最多再问用户几次，避免无限弹窗。
  static const maxCaptchaAttempts = 3;

  /// 二次验证码输错后最多再问用户几次。
  static const maxSmsAttempts = 3;

  PortalHttp _http(int generation) {
    if (_clientGeneration == generation && _client != null) return _client!;
    closeClient();
    _clientGeneration = generation;
    final jar = cookies.openJar();
    if (createHttp case final factory?) {
      final http = factory(jar);
      final index = http.dio.interceptors.indexWhere(
        (interceptor) => interceptor is PortalCookieManager,
      );
      if (index >= 0) {
        http.dio.interceptors[index] = PortalCookieManager(
          jar,
          store: cookies,
          checkSession: () => cookies.checkGeneration(generation),
        );
      }
      return _client = http;
    }
    final trust = AiaTrust.shared;
    final dio =
        Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              headers: {
                'User-Agent': NuistLogin.userAgent,
                'Accept-Language': 'zh-CN,en;q=0.9,en-US;q=0.8',
              },
            ),
          )
          ..httpClientAdapter = IOHttpClientAdapter(
            createHttpClient: trust.createHttpClient,
          )
          ..interceptors.add(
            PortalCookieManager(
              jar,
              store: cookies,
              checkSession: () => cookies.checkGeneration(generation),
            ),
          );
    return _client = PortalHttp(dio, trust: trust);
  }

  /// 绑定页专用的独立客户端：独立 Cookie jar，不触碰现有会话。
  ///
  /// 用户在新账号验证成功后才保存凭据并清理旧会话，因此验证失败时原有登录
  /// 状态不受影响。
  Future<PortalHttp> createBindingClient() async {
    final jar = CookieJar();
    if (createHttp case final factory?) return factory(jar);
    await AiaTrust.shared.preload();
    final trust = AiaTrust.shared;
    final dio =
        Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              headers: {
                'User-Agent': NuistLogin.userAgent,
                'Accept-Language': 'zh-CN,en;q=0.9,en-US;q=0.8',
              },
            ),
          )
          ..httpClientAdapter = IOHttpClientAdapter(
            createHttpClient: trust.createHttpClient,
          )
          ..interceptors.add(PortalCookieManager(jar));
    return PortalHttp(dio, trust: trust);
  }

  /// 用本会话自己的 Cookie 存储登录一次：登录态直接落进 [cookies]。
  ///
  /// 情侣课表的第二个账号用它完成「登录即绑定」——登录页输入的验证码只花一次，
  /// 之后拉课表时 [PortalSession] 能命中同一份 Cookie，不必再提交一次密码。
  Future<PortalHttp> createLoginClient() async {
    final jar = cookies.openJar();
    if (createHttp case final factory?) {
      final http = factory(jar);
      final index = http.dio.interceptors.indexWhere(
        (interceptor) => interceptor is PortalCookieManager,
      );
      if (index >= 0) {
        http.dio.interceptors[index] = PortalCookieManager(jar, store: cookies);
      }
      return http;
    }
    await AiaTrust.shared.preload();
    final trust = AiaTrust.shared;
    final dio =
        Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              headers: {
                'User-Agent': NuistLogin.userAgent,
                'Accept-Language': 'zh-CN,en;q=0.9,en-US;q=0.8',
              },
            ),
          )
          ..httpClientAdapter = IOHttpClientAdapter(
            createHttpClient: trust.createHttpClient,
          )
          ..interceptors.add(PortalCookieManager(jar, store: cookies));
    return PortalHttp(dio, trust: trust);
  }

  /// 兼容入口：返回业务票据 URL。
  Future<String> authenticate(
    String service, {
    void Function(String stage)? onStage,
    bool forceFreshLogin = false,
  }) async => (await authenticateResult(
    service,
    onStage: onStage,
    forceFreshLogin: forceFreshLogin,
  )).landingUri.toString();

  /// 坏 CASTGC 落地失败后，可强制清认证域并用本机账号密码重新登录。
  Future<CasAuthenticationResult> authenticateResult(
    String service, {
    void Function(String stage)? onStage,
    bool forceFreshLogin = false,
  }) {
    final generation = cookies.generation;
    final epoch = _accountGeneration;
    final queued = Stopwatch()..start();
    final cancel = CancelToken();
    Future<void> timeoutCleanup = Future.value();
    var stage = 'cas.queue';
    void check() {
      cookies.checkGeneration(generation);
      if (epoch != _accountGeneration || cancel.isCancelled) {
        throw PortalNetworkError(
          '门户认证已取消，请重试',
          code: 'authentication_superseded',
          stage: stage,
        );
      }
    }

    Future<T> timed<T>(String stageName, Future<T> Function() action) =>
        action().timeout(
          authenticationTimeout,
          onTimeout: () {
            cancel.cancel('本次 CAS 认证超时');
            cookies.invalidateHostRevision(CampusHosts.authserver);
            timeoutCleanup = cookies.clearHost(
              Uri(scheme: 'https', host: CampusHosts.authserver),
              names: {'CASTGC'},
            );
            vpnLog(
              'cas.authentication_timeout',
              fields: {'timeout_ms': authenticationTimeout.inMilliseconds},
            );
            throw PortalNetworkError(
              '门户认证超时，请检查网络后重试',
              code: 'authentication_timeout',
              stage: stageName,
              context: {'timeout_ms': authenticationTimeout.inMilliseconds},
            );
          },
        );

    portalLog('authentication.queued', fields: {'stage': stage});
    final result = _queue.then((_) async {
      check();
      _active.add(cancel);
      try {
        portalLog(
          'authentication.dequeued',
          fields: {'queued_ms': queued.elapsedMilliseconds},
        );
        if (!forceFreshLogin) {
          if (credentialError.value case final error?) {
            throw error;
          }
        }
        if (forceFreshLogin) {
          await timed(
            'cas.clear',
            () => cookies.clearHost(
              Uri(scheme: 'https', host: CampusHosts.authserver),
              names: {'CASTGC'},
            ),
          );
          check();
        }
        final http = _http(generation);
        stage = 'cas.preload';
        if (createHttp == null) {
          await timed('cas.preload', AiaTrust.shared.preload);
        }
        check();
        stage = 'cas.credential';
        final credentials = await timed('cas.credential', _readCredential);
        check();
        if (credentials == null) {
          throw const PortalCredentialError(
            '尚未绑定统一门户，请先完成绑定',
            code: 'credential_unavailable',
            stage: 'cas.credential',
          );
        }

        late final NuistLogin login;
        final deviceFingerprint = await timed(
          'cas.device',
          _readDeviceFingerprint,
        );
        check();
        try {
          login = NuistLogin(
            http: http,
            credentials: credentials,
            cancelToken: cancel,
            deviceFingerprint: deviceFingerprint,
            onStage: (value) {
              stage = 'cas.$value';
              onStage?.call(value);
            },
          );
          try {
            final landing = await timed(
              'cas.opening',
              () => login.open(service, followServiceRedirects: false),
            );
            check();
            if (landing != null) {
              // SSO 票根还在，服务端直接送到了目标服务。
              credentialError.value = null;
              return CasAuthenticationResult(
                landingUri: Uri.parse(landing),
                ssoReused: true,
              );
            }

            stage = 'cas.captcha_check';
            String? captcha;
            if (await timed('cas.captcha_check', login.checkNeedCaptcha)) {
              captcha = await _askCaptcha(login, null, timed, check);
            }
            check();

            for (var attempt = 0; ; attempt++) {
              try {
                final target = await timed(
                  'cas.submitting',
                  () => login.submit(
                    captcha: captcha,
                    followServiceRedirects: false,
                  ),
                );
                check();
                credentialError.value = null;
                return CasAuthenticationResult(landingUri: Uri.parse(target));
              } on PortalCaptchaError catch (error) {
                if (attempt >= maxCaptchaAttempts - 1) {
                  throw PortalLoginError(
                    '验证码多次输入错误，请稍后再试',
                    code: 'captcha_attempts_exceeded',
                    stage: 'cas.submitting',
                    cause: error,
                  );
                }
                captcha = await _askCaptcha(login, error.message, timed, check);
                check();
              }
            }
          } on PortalCredentialError catch (error) {
            check();
            credentialError.value = error;
            rethrow;
          }
        } on PortalSmsRequired catch (signal) {
          check();
          var challenge = signal.challenge;
          for (var attempt = 0; attempt < maxSmsAttempts; attempt++) {
            final code = await _askSms(challenge, check);
            check();
            try {
              final target = await timed(
                'cas.reauth',
                () => login.submitSmsCode(code),
              );
              check();
              credentialError.value = null;
              return CasAuthenticationResult(landingUri: Uri.parse(target));
            } on PortalSmsRequired catch (next) {
              challenge = next.challenge;
            }
          }
          throw const PortalLoginError(
            '二次验证码多次输入错误，请稍后再试',
            code: 'reauth_attempts_exceeded',
            stage: 'cas.reauth',
          );
        }
      } finally {
        _active.remove(cancel);
      }
    });
    // 已开始的 Cookie 存储先排空并清理，迟到网络响应则被 CancelToken 阻断写回。
    // 不等待可能无法取消的凭据平台读取，避免阻塞排在后面的正常认证。
    _queue = result.then<void>(
      (_) => timeoutCleanup.then<void>((_) {}, onError: (_) {}),
      onError: (_) => timeoutCleanup.then<void>((_) {}, onError: (_) {}),
    );
    return result;
  }

  /// 向用户要一次验证码。等待用户输入的时间不计入网络超时。
  Future<String> _askCaptcha(
    NuistLogin login,
    String? message,
    Future<T> Function<T>(String stage, Future<T> Function() action) timed,
    void Function() check,
  ) async {
    check();
    final image = await timed('cas.captcha', login.fetchCaptcha);
    check();
    final text = await _captchaPrompt(
      PortalCaptchaChallenge(image: image, message: message),
    );
    check();
    final code = text?.trim() ?? '';
    if (code.isEmpty) {
      throw const PortalLoginError(
        '已取消验证码输入，请稍后重试',
        code: 'captcha_cancelled',
        stage: 'cas.captcha',
      );
    }
    return code;
  }

  /// 二次认证需要用户输入验证码。等待输入的时间不计入网络超时。
  Future<String> _askSms(
    PortalSmsChallenge challenge,
    void Function() check,
  ) async {
    check();
    final text = await _smsPrompt(challenge);
    check();
    final code = text?.trim() ?? '';
    if (code.isEmpty) {
      throw const PortalLoginError(
        '已取消二次验证，请稍后重试',
        code: 'reauth_cancelled',
        stage: 'cas.reauth',
      );
    }
    return code;
  }

  /// 账号解绑或切换时才取消全队列；单次认证超时绝不调用此路径。
  void closeClient({bool resetQueue = false}) {
    _client?.dio.close(force: true);
    _client = null;
    _clientGeneration = null;
    if (resetQueue) {
      _accountGeneration++;
      for (final cancel in _active) {
        cancel.cancel('账号会话已清除');
      }
      _active.clear();
      _queue = Future.value();
    }
  }
}

/// 声明式会话层使用的认证器名称；保留旧名称供绑定和 VPN 兼容。
typedef CasAuthenticator = CasSession;
