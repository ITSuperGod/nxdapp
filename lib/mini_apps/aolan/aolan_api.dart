import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../../core/auth/portal_cookie_manager.dart';
import '../../core/auth/portal_exceptions.dart';
import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';
import '../../core/logging/http_diagnostics.dart';
import '../../core/network/vpn_dio.dart';
import 'aolan_cookie_store.dart';
import 'aolan_models.dart';
import 'aolan_parser.dart';

/// 奥蓝接口或解析失败；[message] 可直接展示给用户。
class AolanException implements Exception {
  const AolanException(this.message, {this.sessionExpired = false});

  /// 中文错误提示。
  final String message;

  /// 是否因为登录态失效（调用方需要退回登录页）。
  final bool sessionExpired;

  @override
  String toString() => message;
}

/// 登录页需要提交的动态字段与验证码地址。
class AolanLoginPageInfo {
  const AolanLoginPageInfo({
    required this.loginUrl,
    required this.captchaUrl,
    required this.fields,
  });

  /// 登录表单提交地址。
  final Uri loginUrl;

  /// 验证码图片地址。
  final Uri captchaUrl;

  /// 登录表单隐藏字段快照。
  final Map<String, String> fields;
}

/// 一次登录提交的结果。
class AolanLoginOutcome {
  const AolanLoginOutcome.authenticated()
    : isAuthenticated = true,
      message = null;

  const AolanLoginOutcome.rejected(this.message) : isAuthenticated = false;

  /// 是否登录成功。
  final bool isAuthenticated;

  /// 登录被拒绝时的提示。
  final String? message;
}

/// 一次附件下载的结果：原始字节与可选的服务器文件名。
class AolanAttachmentDownload {
  const AolanAttachmentDownload({required this.bytes, this.fileName});

  /// 附件内容。
  final Uint8List bytes;

  /// 服务器在 `Content-Disposition` 中给出的文件名；未提供时为 `null`。
  final String? fileName;
}

/// 奥蓝只读接口抽象，便于控制器测试替换。
abstract interface class AolanGateway {
  Future<AolanLoginPageInfo> fetchLoginPage();

  Future<Uint8List> fetchCaptcha(Uri url);

  Future<AolanLoginOutcome> login({
    required String username,
    required String password,
    required String captcha,
    required AolanLoginPageInfo page,
  });

  Future<bool> checkSession();

  Future<AolanHome> fetchHome();

  Future<AolanAnnouncementPage> fetchAnnouncements();

  Future<AolanAnnouncementPage> openAnnouncementCategory(
    AolanCategory category,
    AolanAnnouncementPage from,
  );

  Future<AolanAnnouncementPage> selectAnnouncementYear(
    String year,
    AolanAnnouncementPage from,
  );

  Future<AolanAnnouncementPage> changeAnnouncementPage(
    AolanAnnouncementPage from, {
    required bool next,
  });

  Future<AolanAnnouncementDetail> fetchAnnouncementDetail(String url);

  /// 携带奥蓝会话下载附件；返回文件字节及可选的服务器文件名。
  Future<AolanAttachmentDownload> downloadAttachment(String url);

  Future<AolanStudentCard> fetchStudentCard();

  Future<AolanFormPage> fetchForm(AolanFormDefinition form);

  Future<Uint8List> fetchBytes(String url);

  void close();
}

/// 奥蓝学生管理系统的原生只读 API。
///
/// 使用独立的 Cookie 容器和独立的 Dio，不复用统一门户会话；密码只在
/// [login] 中做一次 MD5 后提交，不写入磁盘，也不出现在日志字段里。
class AolanApi implements AolanGateway {
  AolanApi({Dio? dio, AolanCookieStore? cookies, Uri? baseUri})
    : _base = baseUri ?? Uri.parse('http://${CampusHosts.aolan}/'),
      _cookies = cookies ?? AolanCookieStore(),
      _ownsDio = dio == null,
      _dio =
          dio ??
          vpnDio(
            options: BaseOptions(
              connectTimeout: const Duration(seconds: 12),
              sendTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 25),
              followRedirects: false,
              headers: const {
                // 必须用桌面浏览器 UA：移动 UA 会让奥蓝把 LOGIN.ASPX 换成
                // 只含 `location="/Mobile/login.aspx"` 的跳转页，拿不到验证码。
                'User-Agent': _userAgent,
                'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
              },
            ),
          ) {
    if (!_dio.interceptors.any(
      (interceptor) => interceptor is PortalCookieManager,
    )) {
      _dio.interceptors.add(PortalCookieManager(_cookies.openJar()));
    }
    installHttpDiagnostics(_dio);
  }

  static final _log = AppLog.logger('mini_apps.aolan.api');
  static const _fallbackCategories = [AolanCategory(label: '最新信息')];
  static const _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  final Uri _base;
  final AolanCookieStore _cookies;
  final bool _ownsDio;
  final Dio _dio;

  @override
  Future<AolanLoginPageInfo> fetchLoginPage() =>
      _log.operation('aolan.login_page', () async {
        const headers = {
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        };
        var response = await _send(
          'GET',
          _base.resolve('LOGIN.ASPX'),
          followRedirects: true,
          headers: headers,
        );
        var html = _requireHtmlOk(response);
        if (isAolanAuthenticatedPage(html, uri: response.uri)) {
          throw const AolanException('当前会话仍然有效，请关闭页面后重新进入');
        }
        var data = parseAolanLoginPage(html);
        // 登录页可能只是跳往手机版登录入口的脚本页（没有验证码 src），
        // 手动跟随一次，确保拿到真实表单和验证码地址。
        if (data.captchaSrc == null) {
          final redirect = aolanLoginPageRedirect(html);
          final target = redirect == null
              ? null
              : _safeResolve(response.uri, redirect);
          if (target != null && target.toString() != response.uri.toString()) {
            final followed = await _send(
              'GET',
              target,
              followRedirects: true,
              headers: headers,
            );
            final followedHtml = _requireHtmlOk(followed);
            if (isAolanAuthenticatedPage(followedHtml, uri: followed.uri)) {
              throw const AolanException('当前会话仍然有效，请关闭页面后重新进入');
            }
            response = followed;
            html = followedHtml;
            data = parseAolanLoginPage(html);
          }
        }
        final action = data.formAction;
        final loginUrl = action == null
            ? response.uri
            : (_safeResolve(response.uri, action) ?? response.uri);
        final captchaSrc = data.captchaSrc;
        final captchaUrl = captchaSrc == null
            ? _base.resolve('/Vcode.ASPX')
            : (_safeResolve(response.uri, captchaSrc) ??
                  _base.resolve('/Vcode.ASPX'));
        _log.debug(
          'login_page.loaded',
          fields: {
            'has_captcha': captchaSrc != null,
            'field_count': data.fields.length,
          },
        );
        return AolanLoginPageInfo(
          loginUrl: _allowedUri(loginUrl),
          captchaUrl: _allowedUri(captchaUrl),
          fields: Map.unmodifiable(data.fields),
        );
      });

  @override
  Future<Uint8List> fetchCaptcha(Uri url) =>
      _log.operation('aolan.captcha', () async {
        final uri = _allowedUri(url);
        final response = await _send(
          'GET',
          uri,
          followRedirects: true,
          headers: const {
            'Accept': 'image/avif,image/webp,image/*,*/*;q=0.8',
            'Cache-Control': 'no-cache',
            'Pragma': 'no-cache',
          },
        );
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw AolanException('验证码加载失败（HTTP ${response.statusCode}），请点击重试');
        }
        final bytes = response.bytes;
        if (bytes.isEmpty || _looksLikeHtmlBytes(bytes)) {
          throw const AolanException('验证码加载失败，请点击图片重试');
        }
        return bytes;
      });

  @override
  Future<AolanLoginOutcome> login({
    required String username,
    required String password,
    required String captcha,
    required AolanLoginPageInfo page,
  }) => _log.operation('aolan.login', () async {
    final loginUri = _allowedUri(page.loginUrl);
    final yxdm = (page.fields['yxdm'] ?? '10300').trim();
    final passwordDigest = yxdm == '10958'
        ? password
        : md5.convert(utf8.encode(password)).toString();
    final fields = <String, String>{
      ...page.fields,
      'userbh': username.trim(),
      'vcode': captcha.trim(),
      'xzbz': '1',
      'yxdm': yxdm,
      'cw': '',
      'pas2s': passwordDigest,
    };
    try {
      final response = await _send(
        'POST',
        loginUri,
        form: fields,
        followRedirects: true,
        privateResponse: true,
        headers: {
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          'Origin': _base.origin,
          'Referer': '${_base.origin}/LOGIN.ASPX',
        },
      );
      if (response.statusCode >= 400) {
        return AolanLoginOutcome.rejected(
          '奥蓝系统暂时不可用（HTTP ${response.statusCode}），请稍后重试',
        );
      }
      var html = _decodeHtml(response);
      var finalUri = response.uri;
      // 登录后的过渡页可能用 meta refresh 或 JS 跳转，忽略强制改密提示，
      // 但跟随真正的页面跳转；最终是否成功只看是不是登录页。
      for (var hop = 0; hop < 3; hop++) {
        if (isAolanLoginHtml(html)) break;
        final target = _landingTarget(html, finalUri);
        if (target == null) break;
        final landed = await _send(
          'GET',
          target,
          followRedirects: true,
          privateResponse: true,
        );
        if (landed.statusCode >= 400) break;
        finalUri = landed.uri;
        html = _decodeHtml(landed);
      }
      if (isAolanLoginHtml(html)) {
        // 学校可能在登录页上用弹窗要求修改初始密码。只要服务端确实建立了
        // 会话（Cookie 可访问业务页），就忽略该提示直接进入；只有会话仍
        // 无效时才按登录失败处理。
        var sessionValid = false;
        try {
          sessionValid = await checkSession();
        } on AolanException {
          sessionValid = false;
        }
        if (!sessionValid) {
          final message = extractAolanLoginError(html);
          _log.debug('login.completed', fields: {'outcome': 'rejected'});
          return AolanLoginOutcome.rejected(message ?? '账号、密码或验证码不正确，请重新输入');
        }
      }
      _log.debug('login.completed', fields: {'outcome': 'accepted'});
      return const AolanLoginOutcome.authenticated();
    } on AolanException {
      _log.debug('login.completed', fields: {'outcome': 'failed'});
      rethrow;
    }
  });

  @override
  Future<bool> checkSession() => _log.operation('aolan.session', () async {
    final response = await _send(
      'GET',
      _base,
      followRedirects: true,
      privateResponse: true,
    );
    if (response.statusCode >= 500) {
      throw AolanException('奥蓝系统暂时不可用（HTTP ${response.statusCode}），请稍后重试');
    }
    if (response.statusCode >= 400) return false;
    final html = _decodeHtml(response);
    final valid = isAolanAuthenticatedPage(html, uri: response.uri);
    _log.debug('session.checked', fields: {'authenticated': valid});
    return valid;
  });

  @override
  Future<AolanHome> fetchHome() => _log.operation('aolan.home', () async {
    final response = await _send(
      'GET',
      _base,
      followRedirects: true,
      privateResponse: true,
    );
    final html = _requireHtmlOk(response);
    _ensureNotLogin(html, response.uri);
    return AolanHome(messages: parseAolanMessages(html));
  });

  @override
  Future<AolanAnnouncementPage> fetchAnnouncements() =>
      _log.operation('aolan.announcements', () async {
        final response = await _send(
          'GET',
          _base.resolve('message/default.aspx'),
          followRedirects: true,
        );
        final html = _requireHtmlOk(response);
        _ensureNotLogin(html, response.uri);
        return parseAolanAnnouncementList(
          html,
          requestUrl: response.uri,
          fallbackCategories: _fallbackCategories,
        );
      });

  @override
  Future<AolanAnnouncementPage> openAnnouncementCategory(
    AolanCategory category,
    AolanAnnouncementPage from,
  ) => _log.operation('aolan.announcements.category', () async {
    final url = category.url;
    if (url != null) {
      final uri = _allowedUri(Uri.parse(url));
      final response = await _send('GET', uri, followRedirects: true);
      final html = _requireHtmlOk(response);
      _ensureNotLogin(html, response.uri);
      return parseAolanAnnouncementList(
        html,
        requestUrl: response.uri,
        categoryLabel: category.label,
        fallbackCategories: from.categories.isEmpty
            ? _fallbackCategories
            : from.categories,
        fallbackYears: from.years,
        fallbackYear: from.selectedYear,
      );
    }
    final filters = <String, String>{
      ...from.formFields,
      'year_xz': from.selectedYear.isNotEmpty
          ? from.selectedYear
          : (from.formFields['year_xz'] ?? ''),
      'xzbz': '1',
      '__EVENTTARGET': category.eventTarget ?? '',
      '__EVENTARGUMENT': category.eventArgument,
      'y_xdm': category.yXdm,
      'y_yhdj': category.yYhdj,
      'y_stfldm': category.yStfldm,
      'y_cxy': category.label,
    };
    return _submitAnnouncementForm(
      from.requestUrl,
      filters,
      categoryLabel: category.label,
      fallbackCategories: from.categories,
      fallbackYears: from.years,
      fallbackYear: from.selectedYear,
    );
  });

  @override
  Future<AolanAnnouncementPage> selectAnnouncementYear(
    String year,
    AolanAnnouncementPage from,
  ) => _log.operation('aolan.announcements.year', () {
    // 年度的 onchange="load1()" 只把 xzbz 置 1 后直接提交表单，
    // 不改动 __EVENTTARGET；分类筛选字段沿用当前页隐藏字段。
    final fields = <String, String>{
      ...from.formFields,
      'year_xz': year,
      'xzbz': '1',
      '__EVENTTARGET': '',
      '__EVENTARGUMENT': '',
    };
    return _submitAnnouncementForm(
      from.requestUrl,
      fields,
      categoryLabel: from.selectedCategory,
      fallbackCategories: from.categories,
      fallbackYears: from.years,
      fallbackYear: year,
    );
  });

  @override
  Future<AolanAnnouncementPage> changeAnnouncementPage(
    AolanAnnouncementPage from, {
    required bool next,
  }) => _log.operation('aolan.announcements.page', () {
    final target = next
        ? (from.nextTarget ?? 'btnNext')
        : (from.prevTarget ?? 'btnPrev');
    final fields = <String, String>{
      ...from.formFields,
      '__EVENTTARGET': target,
      '__EVENTARGUMENT': '',
    };
    if (target == 'btnNext') {
      fields.putIfAbsent('btnNext', () => '下一页');
    } else if (target == 'btnPrev') {
      fields.putIfAbsent('btnPrev', () => '上一页');
    }
    return _submitAnnouncementForm(
      from.requestUrl,
      fields,
      categoryLabel: from.selectedCategory,
      fallbackCategories: from.categories,
      fallbackYears: from.years,
      fallbackYear: from.selectedYear,
    );
  });

  Future<AolanAnnouncementPage> _submitAnnouncementForm(
    String requestUrl,
    Map<String, String> fields, {
    required String categoryLabel,
    required List<AolanCategory> fallbackCategories,
    required List<String> fallbackYears,
    required String fallbackYear,
  }) async {
    final uri = _allowedUri(Uri.parse(requestUrl));
    final response = await _send(
      'POST',
      uri,
      form: fields,
      followRedirects: true,
    );
    final html = _requireHtmlOk(response);
    _ensureNotLogin(html, response.uri);
    return parseAolanAnnouncementList(
      html,
      requestUrl: response.uri,
      categoryLabel: categoryLabel,
      fallbackCategories: fallbackCategories,
      fallbackYears: fallbackYears,
      fallbackYear: fallbackYear,
    );
  }

  @override
  Future<AolanAnnouncementDetail> fetchAnnouncementDetail(String url) =>
      _log.operation('aolan.announcement_detail', () async {
        final uri = _allowedUri(Uri.parse(url));
        final response = await _send('GET', uri, followRedirects: true);
        final html = _requireHtmlOk(response);
        _ensureNotLogin(html, response.uri);
        return parseAolanAnnouncementDetail(html, requestUrl: response.uri);
      });

  @override
  Future<AolanAttachmentDownload> downloadAttachment(String url) =>
      _log.operation('aolan.attachment', () async {
        final Uri uri;
        try {
          uri = _allowedUri(Uri.parse(url));
        } on FormatException {
          throw const AolanException('附件下载地址格式无效');
        }
        final response = await _send(
          'GET',
          uri,
          followRedirects: true,
          receiveTimeout: const Duration(minutes: 3),
          headers: {'Accept': '*/*', 'Referer': '${_base.origin}/'},
        );
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw AolanException('附件下载失败（HTTP ${response.statusCode}）');
        }
        final bytes = response.bytes;
        if (bytes.isEmpty) {
          throw const AolanException('附件内容为空');
        }
        final contentType =
            (response.headers.value(HttpHeaders.contentTypeHeader) ?? '')
                .toLowerCase();
        final looksHtml =
            contentType.contains('text/html') ||
            contentType.contains('application/xhtml') ||
            _looksLikeHtmlBytes(bytes);
        if (looksHtml) {
          final text = _decodeHtml(response);
          final path = response.uri.path.toLowerCase();
          if (isAolanLoginHtml(text) ||
              path.endsWith('/login.aspx') ||
              path.endsWith('/mobile/login.aspx')) {
            throw const AolanException('登录状态已失效，请重新登录', sessionExpired: true);
          }
          if (text.contains('已不存在') || text.contains('不存在')) {
            throw const AolanException('附件已不存在或已被删除');
          }
          throw const AolanException('附件下载失败：服务器未返回文件');
        }
        _log.debug(
          'attachment.downloaded',
          fields: {
            'size_bytes': bytes.length,
            'content_type': contentType.isEmpty ? 'unknown' : contentType,
          },
        );
        return AolanAttachmentDownload(
          bytes: bytes,
          fileName: _attachmentFileName(response.headers),
        );
      });

  @override
  Future<AolanStudentCard> fetchStudentCard() =>
      _log.operation('aolan.student_card', () async {
        final response = await _send(
          'GET',
          _base.resolve('/mobile/dzxsz.aspx'),
          followRedirects: true,
          privateResponse: true,
        );
        final html = _requireHtmlOk(response);
        _ensureNotLogin(html, response.uri);
        return parseAolanStudentCard(html, requestUrl: response.uri);
      });

  @override
  Future<AolanFormPage> fetchForm(AolanFormDefinition form) =>
      _log.operation('aolan.form', () async {
        final response = await _send(
          'GET',
          _base.resolve('/mobile/rsbulid/r_3_3_${form.km}.aspx?mobbz=1'),
          followRedirects: true,
          privateResponse: true,
        );
        final html = _requireHtmlOk(response);
        _ensureNotLogin(html, response.uri);
        return parseAolanFormPage(
          html,
          requestUrl: response.uri,
          fallbackTitle: form.label,
        );
      });

  @override
  Future<Uint8List> fetchBytes(String url) async {
    final uri = _allowedUri(Uri.parse(url));
    final response = await _send(
      'GET',
      uri,
      followRedirects: true,
      headers: const {'Accept': 'image/avif,image/webp,image/*,*/*;q=0.8'},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AolanException('图片加载失败（HTTP ${response.statusCode}）');
    }
    if (response.bytes.isEmpty) {
      throw const AolanException('图片为空');
    }
    return response.bytes;
  }

  @override
  void close() {
    if (_ownsDio) _dio.close(force: true);
  }

  Uri _allowedUri(Uri uri) {
    if (!_isAllowed(uri)) {
      throw const AolanException('地址不属于奥蓝学生管理系统，已停止访问');
    }
    return uri;
  }

  bool _isAllowed(Uri uri) =>
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.toLowerCase() == _base.host.toLowerCase() &&
      uri.port == _base.port &&
      uri.userInfo.isEmpty;

  Uri? _safeResolve(Uri base, String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    try {
      final resolved = base.resolve(trimmed);
      return _isAllowed(resolved) ? resolved : null;
    } on FormatException {
      return null;
    }
  }

  Future<_AolanResponse> _send(
    String method,
    Uri uri, {
    Map<String, String>? form,
    Map<String, String>? headers,
    bool followRedirects = true,
    Duration? receiveTimeout,
    // 奥蓝登录后的每个页面顶部都含「欢迎你: 姓名」，公告/消息/学生证/表单
    // 也都带个人信息，因此默认整条响应正文只记录脱敏占位。
    bool privateResponse = true,
  }) async {
    if (!_isAllowed(uri)) {
      throw const AolanException('地址不属于奥蓝学生管理系统，已停止访问');
    }
    var currentUri = uri;
    var currentMethod = method.toUpperCase();
    Object? data = form == null ? null : Map<String, String>.from(form);
    var currentHeaders = <String, dynamic>{...?headers};
    String? contentType = form != null && currentMethod == 'POST'
        ? Headers.formUrlEncodedContentType
        : null;
    for (var hop = 0; hop <= 10; hop++) {
      final Response<List<int>> response;
      try {
        response = await _dio.requestUri<List<int>>(
          currentUri,
          data: data,
          options: Options(
            method: currentMethod,
            responseType: ResponseType.bytes,
            followRedirects: false,
            validateStatus: (status) => status != null && status < 600,
            contentType: contentType,
            receiveTimeout: receiveTimeout,
            headers: currentHeaders.isEmpty ? null : currentHeaders,
            extra: privateResponse
                ? const {diagnosticsPrivateResponseKey: true}
                : null,
          ),
        );
      } on DioException catch (error, stackTrace) {
        final kind = switch (error.type) {
          DioExceptionType.connectionTimeout ||
          DioExceptionType.sendTimeout ||
          DioExceptionType.receiveTimeout => 'timeout',
          DioExceptionType.cancel => 'cancelled',
          _ => 'network',
        };
        _log.warning(
          'request.failed',
          fields: {'method': currentMethod, 'error_kind': kind},
          error: error,
          stackTrace: stackTrace,
          errorKind: AppLog.errorKindFor(error),
        );
        throw AolanException(_networkMessage(error));
      }
      final status = response.statusCode ?? 0;
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (followRedirects &&
          _isRedirect(status) &&
          location != null &&
          location.isNotEmpty) {
        final Uri target;
        try {
          target = currentUri.resolve(location);
        } on FormatException {
          throw const AolanException('登录跳转地址格式无效');
        }
        if (!_isAllowed(target)) {
          throw const AolanException('登录跳转到了非奥蓝地址，已停止访问');
        }
        final postToGet =
            status == 303 ||
            ((status == 301 || status == 302) && currentMethod == 'POST');
        currentUri = target;
        if (postToGet) {
          currentMethod = 'GET';
          data = null;
          contentType = null;
          currentHeaders.removeWhere(
            (key, _) => const {
              'content-type',
              'content-length',
              'content-encoding',
              'transfer-encoding',
            }.contains(key.toLowerCase()),
          );
        }
        continue;
      }
      return _AolanResponse(
        uri: currentUri,
        statusCode: status,
        headers: response.headers,
        bytes: _toBytes(response.data),
      );
    }
    throw const AolanException('页面跳转次数过多，请稍后重试');
  }

  String _decodeHtml(_AolanResponse response) => decodeAolanBytes(
    response.bytes,
    contentType: response.headers.value(HttpHeaders.contentTypeHeader),
  );

  String _requireHtmlOk(_AolanResponse response) {
    if (response.statusCode >= 400) {
      throw AolanException('奥蓝系统返回异常（HTTP ${response.statusCode}），请稍后重试');
    }
    return _decodeHtml(response);
  }

  void _ensureNotLogin(String html, Uri uri) {
    final path = uri.path.toLowerCase();
    if (isAolanLoginHtml(html) ||
        path.endsWith('/login.aspx') ||
        path.endsWith('/mobile/login.aspx')) {
      throw const AolanException('登录状态已失效，请重新登录', sessionExpired: true);
    }
  }

  Uri? _landingTarget(String html, Uri base) {
    if (isAolanLoginHtml(html)) return null;
    if (isAolanAuthenticatedPage(html, uri: base)) return null;
    final candidates = <String?>[aolanMetaRefreshTarget(html)];
    final patterns = <RegExp>[
      RegExp(
        r'''(?:window|top|self|parent)?\.?location(?:\.href)?\s*=\s*['"]([^'"]+)['"]''',
        caseSensitive: false,
      ),
      RegExp(
        r'''location\.replace\(\s*['"]([^'"]+)['"]''',
        caseSensitive: false,
      ),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(html);
      if (match != null) candidates.add(match[1]);
    }
    for (final raw in candidates) {
      if (raw == null) continue;
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      final lower = trimmed.toLowerCase();
      if (lower.startsWith('javascript:') || lower.startsWith('#')) continue;
      if (!lower.contains('.aspx') &&
          !trimmed.startsWith('/') &&
          !trimmed.startsWith('./') &&
          !trimmed.startsWith('../')) {
        continue;
      }
      final target = _safeResolve(base, trimmed);
      if (target == null) continue;
      final path = target.path.toLowerCase();
      if (path.endsWith('/login.aspx') ||
          path.endsWith('/mobile/login.aspx') ||
          target.toString() == base.toString()) {
        continue;
      }
      return target;
    }
    return null;
  }

  static bool _isRedirect(int status) =>
      const {301, 302, 303, 307, 308}.contains(status);

  static bool _looksLikeHtmlBytes(Uint8List bytes) {
    var index = 0;
    while (index < bytes.length && index < 16) {
      final byte = bytes[index];
      if (byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09) {
        index++;
        continue;
      }
      return byte == 0x3C; // '<'
    }
    return false;
  }

  static Uint8List _toBytes(Object? raw) {
    if (raw == null) return Uint8List(0);
    if (raw is Uint8List) return raw;
    if (raw is List<int>) return Uint8List.fromList(raw);
    if (raw is String) return Uint8List.fromList(utf8.encode(raw));
    return Uint8List(0);
  }

  static String _networkMessage(DioException error) {
    final cause = error.error;
    if (cause is PortalNetworkError) return cause.message;
    if (cause is PortalException) return cause.message;
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => '请求超时，请检查校园网络后重试',
      DioExceptionType.cancel => '请求已取消',
      DioExceptionType.connectionError ||
      DioExceptionType.badCertificate => '无法连接奥蓝系统，请检查校园网络或 VPN 后重试',
      _ when cause is SocketException || cause is HandshakeException =>
        '无法连接奥蓝系统，请检查校园网络或 VPN 后重试',
      _ => '请求失败，请稍后重试',
    };
  }
}

/// 从 `Content-Disposition` 中提取文件名，支持普通 `filename` 与 `filename*`。
///
/// 奥蓝返回的文件名是百分号编码（如 `%E9%80%9A%E7%9F%A5.pdf`），这里尽力解码；
/// 无法解码或路径部分异常时回退为 `null`，由调用方使用页面上的显示名称。
String? _attachmentFileName(Headers headers) {
  final raw = headers.value('content-disposition');
  if (raw == null || raw.isEmpty) return null;
  String? candidate;
  final starMatch = RegExp(
    r'''filename\*\s*=\s*[^']*'[^']*'([^;]+)''',
    caseSensitive: false,
  ).firstMatch(raw);
  if (starMatch != null) {
    candidate = starMatch[1]?.trim();
  }
  if (candidate == null || candidate.isEmpty) {
    final plainMatch = RegExp(
      r'''filename\s*=\s*(?:"([^"]*)"|([^;]+))''',
      caseSensitive: false,
    ).firstMatch(raw);
    candidate = (plainMatch?[1] ?? plainMatch?[2])?.trim();
  }
  if (candidate == null || candidate.isEmpty) return null;
  var fileName = candidate;
  if (fileName.contains('%')) {
    try {
      final decoded = Uri.decodeComponent(fileName);
      if (!decoded.contains('\uFFFD')) fileName = decoded;
    } catch (_) {
      // 保留原始文件名，后续由调用方清洗。
    }
  }
  final last = fileName
      .replaceAll('\\', '/')
      .split('/')
      .last
      .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '')
      .trim();
  if (last.isEmpty || last == '.' || last == '..') return null;
  return last;
}

class _AolanResponse {
  const _AolanResponse({
    required this.uri,
    required this.statusCode,
    required this.headers,
    required this.bytes,
  });

  final Uri uri;
  final int statusCode;
  final Headers headers;
  final Uint8List bytes;
}
