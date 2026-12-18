import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/app_directories.dart';
import '../../core/config/campus_config.dart';
import 'aolan_api.dart';
import 'aolan_cookie_store.dart';
import 'aolan_models.dart';

/// 奥蓝原生小程序的会话与只读数据控制器。
///
/// 只保存会话 Cookie；账号、密码、验证码仅在登录请求的局部变量中使用，
/// 不写入磁盘，也不出现在日志字段里。
class AolanController extends ChangeNotifier {
  factory AolanController({AolanGateway? api, AolanCookieStore? cookies}) {
    if (api != null) {
      return AolanController._(
        api,
        cookies ?? AolanCookieStore(),
        ownsApi: false,
      );
    }
    // API 与控制器共用同一个 Cookie 存储实例，保证清除与校验看到同一份会话。
    final store = cookies ?? AolanCookieStore();
    return AolanController._(AolanApi(cookies: store), store, ownsApi: true);
  }

  AolanController._(this._api, this._cookies, {required this._ownsApi});

  final AolanGateway _api;
  final bool _ownsApi;
  final AolanCookieStore _cookies;
  bool _disposed = false;

  /// 当前登录状态。
  AolanAuthStatus status = AolanAuthStatus.checking;

  /// 正在提交登录。
  bool loggingIn = false;

  /// 登录表单错误提示。
  String? loginError;

  /// 会话相关提示（失效、退出或检查失败）。
  String? sessionNotice;

  /// 正在加载验证码。
  bool captchaLoading = false;

  /// 验证码图片字节。
  Uint8List? captchaBytes;

  /// 验证码加载失败提示。
  String? captchaError;

  AolanLoginPageInfo? _loginPage;
  Future<void>? _startFuture;

  // 公告通知状态
  bool announcementsLoading = false;
  bool announcementsLoaded = false;
  String? announcementsError;
  List<AolanAnnouncementItem> announcements = const [];
  List<AolanCategory> categories = const [];
  List<String> years = const [];
  String selectedCategory = '最新信息';
  String selectedYear = '';
  int announcementPage = 1;
  int announcementTotalPages = 1;
  int? announcementTotalCount;
  AolanAnnouncementPage? _announcementContext;

  // 我的消息（首页审批提醒）
  bool messagesLoading = false;
  bool messagesLoaded = false;
  String? messagesError;
  List<AolanMessage> messages = const [];

  // 学生证
  bool studentCardLoading = false;
  bool studentCardLoaded = false;
  String? studentCardError;
  AolanStudentCard? studentCard;

  /// 学生证照片字节。
  Uint8List? studentPhotoBytes;

  /// 学生证照片是否正在加载。
  bool studentPhotoLoading = false;

  // 申请表单只读状态
  final Map<String, AolanFormPage> _formPages = {};
  final Set<String> _formLoading = {};
  final Map<String, String> _formErrors = {};

  /// 已加载的申请表单页面；未加载时为 `null`。
  AolanFormPage? formPage(String km) => _formPages[km];

  /// 指定申请表单是否正在加载。
  bool isFormLoading(String km) => _formLoading.contains(km);

  /// 指定申请表单的加载错误。
  String? formError(String km) => _formErrors[km];

  /// 冷启动/进入页面时恢复会话：只有存在 Cookie 时才向学校校验登录态。
  Future<void> ensureStarted() => _startFuture ??= _start();

  Future<void> _start() async {
    status = AolanAuthStatus.checking;
    sessionNotice = null;
    _notify();
    try {
      if (!await _cookies.hasCookies()) {
        if (_disposed) return;
        _enterUnauthenticated();
        return;
      }
      final valid = await _api.checkSession();
      if (_disposed) return;
      if (valid) {
        status = AolanAuthStatus.authenticated;
        _notify();
        return;
      }
      await _cookies.clear();
      if (_disposed) return;
      _enterUnauthenticated(notice: '登录状态已失效，请重新登录');
    } on AolanException catch (error) {
      if (_disposed) return;
      _enterUnauthenticated(notice: error.message);
    } catch (_) {
      if (_disposed) return;
      _enterUnauthenticated(notice: '无法验证登录状态，请检查网络后重试');
    }
  }

  void _enterUnauthenticated({String? notice}) {
    status = AolanAuthStatus.unauthenticated;
    sessionNotice = notice;
    loginError = null;
    loggingIn = false;
    _resetData();
    _notify();
    unawaited(refreshCaptcha());
  }

  /// 重新获取登录页字段与验证码图片。
  Future<void> refreshCaptcha() async {
    if (captchaLoading) return;
    captchaLoading = true;
    captchaError = null;
    captchaBytes = null;
    _loginPage = null;
    _notify();
    try {
      final page = await _api.fetchLoginPage();
      if (_disposed) return;
      final bytes = await _api.fetchCaptcha(page.captchaUrl);
      if (_disposed) return;
      _loginPage = page;
      captchaBytes = bytes;
    } on AolanException catch (error) {
      if (_disposed) return;
      captchaError = error.message;
    } catch (_) {
      if (_disposed) return;
      captchaError = '验证码加载失败，请点击重试';
    } finally {
      captchaLoading = false;
      _notify();
    }
  }

  /// 用奥蓝独立账号登录；成功后直接进入主界面，不处理强制改密提示。
  Future<bool> login({
    required String username,
    required String password,
    required String captcha,
  }) async {
    if (loggingIn) return false;
    if (username.trim().isEmpty) {
      loginError = '请输入奥蓝账号';
      _notify();
      return false;
    }
    if (password.isEmpty) {
      loginError = '请输入密码';
      _notify();
      return false;
    }
    if (captcha.trim().isEmpty) {
      loginError = '请输入验证码';
      _notify();
      return false;
    }
    final page = _loginPage;
    if (page == null) {
      loginError = captchaLoading ? '登录页正在加载，请稍候' : '验证码尚未就绪，请点击图片刷新后重试';
      _notify();
      return false;
    }
    loggingIn = true;
    loginError = null;
    sessionNotice = null;
    _notify();
    try {
      final outcome = await _api.login(
        username: username,
        password: password,
        captcha: captcha,
        page: page,
      );
      if (_disposed) return false;
      if (outcome.isAuthenticated) {
        loggingIn = false;
        status = AolanAuthStatus.authenticated;
        loginError = null;
        sessionNotice = null;
        _resetData();
        _notify();
        return true;
      }
      loggingIn = false;
      loginError = outcome.message ?? '账号、密码或验证码不正确，请重新输入';
      _notify();
      unawaited(refreshCaptcha());
      return false;
    } on AolanException catch (error) {
      if (_disposed) return false;
      loggingIn = false;
      loginError = error.message;
      _notify();
      unawaited(refreshCaptcha());
      return false;
    } catch (_) {
      if (_disposed) return false;
      loggingIn = false;
      loginError = '登录失败，请稍后重试';
      _notify();
      unawaited(refreshCaptcha());
      return false;
    }
  }

  /// 退出奥蓝登录并清除本机会话 Cookie。
  Future<void> logout() async {
    await _cookies.clear();
    if (_disposed) return;
    loggingIn = false;
    loginError = null;
    status = AolanAuthStatus.unauthenticated;
    sessionNotice = '已退出登录，请重新输入账号密码';
    _resetData();
    _notify();
    unawaited(refreshCaptcha());
  }

  /// 读取本机保存的奥蓝会话 Cookie，只用于注入奥蓝同主机 WebView。
  ///
  /// 分别按 http/https 读取，避免 secure Cookie 被 scheme 过滤掉。
  Future<List<Cookie>> sessionCookiesForWebView() async {
    final merged = <String, Cookie>{};
    for (final scheme in const ['http', 'https']) {
      final uri = Uri(scheme: scheme, host: CampusHosts.aolan);
      for (final cookie in await _cookies.loadForRequest(uri)) {
        merged[cookie.name] = cookie;
      }
    }
    return merged.values.toList(growable: false);
  }

  /// 专用 WebView 发现登录页时，通知控制器退回登录状态。
  void reportSessionExpired([String? message]) {
    _handleSessionExpired(message);
  }

  /// 加载公告第一页（下拉刷新时 [force] 为 true）。
  Future<void> loadAnnouncements({bool force = false}) async {
    if (announcementsLoading) return;
    if (announcementsLoaded && !force) return;
    announcementsError = null;
    await _runAnnouncementAction(_api.fetchAnnouncements);
  }

  /// 切换公告分类。
  Future<void> selectAnnouncementCategory(String label) async {
    if (announcementsLoading || label == selectedCategory) return;
    final current = _announcementContext;
    if (current == null) return;
    AolanCategory? found;
    for (final category in categories) {
      if (category.label == label) {
        found = category;
        break;
      }
    }
    if (found == null) return;
    final target = found;
    await _runAnnouncementAction(
      () => _api.openAnnouncementCategory(target, current),
    );
  }

  /// 切换公告年度。
  Future<void> selectAnnouncementYear(String year) async {
    if (announcementsLoading || year == selectedYear) return;
    final current = _announcementContext;
    if (current == null) return;
    await _runAnnouncementAction(
      () => _api.selectAnnouncementYear(year, current),
    );
  }

  /// 公告下一页。
  Future<void> nextAnnouncementPage() => _changeAnnouncementPage(next: true);

  /// 公告上一页。
  Future<void> previousAnnouncementPage() =>
      _changeAnnouncementPage(next: false);

  Future<void> _changeAnnouncementPage({required bool next}) async {
    if (announcementsLoading) return;
    final current = _announcementContext;
    if (current == null) return;
    if (next && !current.hasNext) return;
    if (!next && !current.hasPrev) return;
    await _runAnnouncementAction(
      () => _api.changeAnnouncementPage(current, next: next),
    );
  }

  Future<void> _runAnnouncementAction(
    Future<AolanAnnouncementPage> Function() action,
  ) async {
    announcementsLoading = true;
    announcementsError = null;
    _notify();
    try {
      final page = await action();
      if (_disposed) return;
      _applyAnnouncements(page);
      announcementsLoaded = true;
    } on AolanException catch (error) {
      if (_disposed) return;
      if (error.sessionExpired) {
        _handleSessionExpired(error.message);
        return;
      }
      announcementsError = error.message;
    } catch (_) {
      if (_disposed) return;
      announcementsError = '公告加载失败，请稍后重试';
    } finally {
      announcementsLoading = false;
      _notify();
    }
  }

  void _applyAnnouncements(AolanAnnouncementPage page) {
    _announcementContext = page;
    announcements = List.unmodifiable(page.items);
    final category = page.selectedCategory.isEmpty
        ? '最新信息'
        : page.selectedCategory;
    selectedCategory = category;
    categories = List.unmodifiable(
      page.categories.isNotEmpty
          ? page.categories
          : [AolanCategory(label: category)],
    );
    years = List.unmodifiable(page.years);
    selectedYear = page.selectedYear;
    announcementPage = page.page;
    announcementTotalPages = page.totalPages < 1 ? 1 : page.totalPages;
    announcementTotalCount = page.totalCount;
  }

  /// 下载公告附件到应用缓存目录，返回可直接交给系统应用打开的文件。
  ///
  /// 压缩包会被拒绝；下载过程沿用奥蓝独立会话，登录态失效时自动退回登录页。
  Future<File> downloadAttachment(AolanAttachment attachment) async {
    if (attachment.isArchive) {
      throw const AolanException('压缩包暂不支持在线打开');
    }
    final url = attachment.downloadUrl;
    if (url == null || url.isEmpty) {
      throw const AolanException('该附件暂不支持下载');
    }
    try {
      final download = await _api.downloadAttachment(url);
      final rawServerName = download.fileName?.trim();
      final serverName = rawServerName == null || rawServerName.isEmpty
          ? null
          : rawServerName;
      if ((serverName != null && isAolanArchiveName(serverName)) ||
          isAolanArchiveName(attachment.name)) {
        throw const AolanException('压缩包暂不支持在线打开');
      }
      return await _saveAttachment(attachment, download, serverName);
    } on AolanException catch (error) {
      if (error.sessionExpired) _handleSessionExpired(error.message);
      rethrow;
    }
  }

  Future<File> _saveAttachment(
    AolanAttachment attachment,
    AolanAttachmentDownload download,
    String? serverName,
  ) async {
    final cache = await AppDirectories.temporary();
    final separator = Platform.pathSeparator;
    final directory = Directory('${cache.path}${separator}aolan_attachments');
    await directory.create(recursive: true);
    final target = await directory.createTemp('attachment-');
    try {
      var name = _sanitizeAttachmentName(serverName ?? attachment.name);
      if (aolanAttachmentExtension(name) == null) {
        final extension =
            aolanAttachmentExtension(attachment.name) ??
            aolanAttachmentExtension(serverName ?? '');
        if (extension != null) name = '$name.$extension';
      }
      final file = File('${target.path}$separator$name');
      await file.writeAsBytes(download.bytes, flush: true);
      await _trimAttachmentCache(directory, preserve: target);
      return file;
    } catch (_) {
      try {
        await target.delete(recursive: true);
      } on FileSystemException {
        // 清理失败时保留原始写入错误。
      }
      rethrow;
    }
  }

  /// 调用原生通道把已下载的附件交给系统应用选择器打开。
  Future<void> openDownloadedAttachment(File file) async {
    final mimeType = _mimeTypeForName(file.path);
    try {
      await const MethodChannel(
        'com.itsupergod.xingli/attachment_actions',
      ).invokeMethod<void>('open', {'path': file.path, 'mimeType': ?mimeType});
    } on MissingPluginException {
      throw const AolanException('当前平台暂不支持调用系统应用打开附件');
    } on PlatformException catch (error) {
      final message = switch (error.code) {
        'no_app' => '本机没有可打开此附件的应用',
        _ => '无法用其他应用打开此附件，请重试',
      };
      throw AolanException(message);
    }
  }

  /// 打开公告详情；登录态失效时自动退回登录页。
  Future<AolanAnnouncementDetail> fetchAnnouncementDetail(String url) async {
    try {
      return await _api.fetchAnnouncementDetail(url);
    } on AolanException catch (error) {
      if (error.sessionExpired) _handleSessionExpired(error.message);
      rethrow;
    }
  }

  /// 加载首页消息/审批提醒。
  Future<void> loadMessages({bool force = false}) async {
    if (messagesLoading) return;
    if (messagesLoaded && !force) return;
    messagesLoading = true;
    messagesError = null;
    _notify();
    try {
      final home = await _api.fetchHome();
      if (_disposed) return;
      messages = List.unmodifiable(home.messages);
      messagesLoaded = true;
    } on AolanException catch (error) {
      if (_disposed) return;
      if (error.sessionExpired) {
        _handleSessionExpired(error.message);
        return;
      }
      messagesError = error.message;
    } catch (_) {
      if (_disposed) return;
      messagesError = '消息加载失败，请稍后重试';
    } finally {
      messagesLoading = false;
      _notify();
    }
  }

  /// 加载学生证与基本信息。
  Future<void> loadStudentCard({bool force = false}) async {
    if (studentCardLoading) return;
    if (studentCardLoaded && !force) return;
    studentCardLoading = true;
    studentCardError = null;
    _notify();
    try {
      final card = await _api.fetchStudentCard();
      if (_disposed) return;
      studentCard = card;
      studentCardLoaded = true;
      studentPhotoBytes = null;
      studentPhotoLoading = false;
      final photoUrl = card.photoUrl;
      if (photoUrl != null && photoUrl.isNotEmpty) {
        unawaited(_loadStudentPhoto(photoUrl));
      }
    } on AolanException catch (error) {
      if (_disposed) return;
      if (error.sessionExpired) {
        _handleSessionExpired(error.message);
        return;
      }
      studentCardError = error.message;
    } catch (_) {
      if (_disposed) return;
      studentCardError = '学生证信息加载失败，请稍后重试';
    } finally {
      studentCardLoading = false;
      _notify();
    }
  }

  Future<void> _loadStudentPhoto(String url) async {
    studentPhotoLoading = true;
    _notify();
    try {
      final bytes = await _api.fetchBytes(url);
      if (_disposed) return;
      studentPhotoBytes = bytes;
    } catch (_) {
      // 照片加载失败不影响文字信息展示。
    } finally {
      studentPhotoLoading = false;
      _notify();
    }
  }

  /// 加载某个申请表单的只读状态（已加载过则直接复用）。
  Future<void> ensureFormLoaded(
    AolanFormDefinition form, {
    bool force = false,
  }) async {
    final km = form.km;
    if (_formLoading.contains(km)) return;
    if (_formPages.containsKey(km) && !force) return;
    _formLoading.add(km);
    _formErrors.remove(km);
    _notify();
    try {
      final page = await _api.fetchForm(form);
      if (_disposed) return;
      _formPages[km] = page;
    } on AolanException catch (error) {
      if (_disposed) return;
      if (error.sessionExpired) {
        _handleSessionExpired(error.message);
        return;
      }
      _formErrors[km] = error.message;
    } catch (_) {
      if (_disposed) return;
      _formErrors[km] = '表单加载失败，请稍后重试';
    } finally {
      _formLoading.remove(km);
      _notify();
    }
  }

  void _handleSessionExpired([String? message]) {
    if (_disposed) return;
    if (status != AolanAuthStatus.authenticated) return;
    status = AolanAuthStatus.unauthenticated;
    sessionNotice = message ?? '登录状态已失效，请重新登录';
    loginError = null;
    loggingIn = false;
    _resetData();
    unawaited(_cookies.clear());
    _notify();
    unawaited(refreshCaptcha());
  }

  void _resetData() {
    _announcementContext = null;
    announcementsLoading = false;
    announcementsLoaded = false;
    announcementsError = null;
    announcements = const [];
    categories = const [];
    years = const [];
    selectedCategory = '最新信息';
    selectedYear = '';
    announcementPage = 1;
    announcementTotalPages = 1;
    announcementTotalCount = null;

    messagesLoading = false;
    messagesLoaded = false;
    messagesError = null;
    messages = const [];

    studentCardLoading = false;
    studentCardLoaded = false;
    studentCardError = null;
    studentCard = null;
    studentPhotoBytes = null;
    studentPhotoLoading = false;

    _formPages.clear();
    _formLoading.clear();
    _formErrors.clear();

    _loginPage = null;
    captchaBytes = null;
    captchaError = null;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_ownsApi) _api.close();
    super.dispose();
  }
}

String _sanitizeAttachmentName(String raw) {
  var name = raw.trim().split(RegExp(r'[/\\]')).last.trim();
  name = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f\x7f]'), '_');
  while (name.startsWith('.')) {
    name = name.substring(1);
  }
  name = name.trim();
  if (name.isEmpty) name = '奥蓝附件';
  if (name.length > 120) {
    final extension = aolanAttachmentExtension(name);
    if (extension != null && extension.length + 1 < 120) {
      final base = name.substring(0, name.length - extension.length - 1);
      name = '${base.substring(0, 120 - extension.length - 1)}.$extension';
    } else {
      name = name.substring(0, 120);
    }
  }
  return name;
}

Future<void> _trimAttachmentCache(
  Directory directory, {
  required Directory preserve,
  Duration maxAge = const Duration(days: 7),
  int maxBytes = 128 * 1024 * 1024,
}) async {
  try {
    final cutoff = DateTime.now().subtract(maxAge);
    final entries =
        <({FileSystemEntity entity, int bytes, DateTime modified})>[];
    await for (final entity in directory.list(followLinks: false)) {
      try {
        if (await FileSystemEntity.identical(entity.path, preserve.path)) {
          continue;
        }
      } on FileSystemException {
        continue;
      }
      final info = await _cacheEntryInfo(entity);
      if (info == null) continue;
      entries.add((entity: entity, bytes: info.bytes, modified: info.modified));
    }
    entries.sort((a, b) => b.modified.compareTo(a.modified));
    final preserved = await _cacheEntryInfo(preserve);
    var keptBytes = preserved?.bytes ?? 0;
    for (final entry in entries) {
      final expired = entry.modified.isBefore(cutoff);
      final overBudget = keptBytes + entry.bytes > maxBytes;
      if (expired || overBudget) {
        try {
          await entry.entity.delete(recursive: true);
        } on FileSystemException {
          // 单个缓存清理失败不影响当前附件。
        }
      } else {
        keptBytes += entry.bytes;
      }
    }
  } on FileSystemException {
    // 缓存清理失败不影响当前附件下载结果。
  }
}

Future<({int bytes, DateTime modified})?> _cacheEntryInfo(
  FileSystemEntity entity,
) async {
  try {
    if (entity is File) {
      final stat = await entity.stat();
      return (bytes: stat.size, modified: stat.modified);
    }
    if (entity is Directory) {
      var bytes = 0;
      DateTime? newest;
      await for (final child in entity.list(
        recursive: true,
        followLinks: false,
      )) {
        if (child is! File) continue;
        final stat = await child.stat();
        bytes += stat.size;
        if (newest == null || stat.modified.isAfter(newest)) {
          newest = stat.modified;
        }
      }
      final modified = newest ?? (await entity.stat()).modified;
      return (bytes: bytes, modified: modified);
    }
  } on FileSystemException {
    return null;
  }
  return null;
}

String? _mimeTypeForName(String name) {
  final extension = aolanAttachmentExtension(name);
  if (extension == null) return null;
  return switch (extension) {
    'pdf' => 'application/pdf',
    'doc' => 'application/msword',
    'docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls' => 'application/vnd.ms-excel',
    'xlsx' =>
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'ppt' => 'application/vnd.ms-powerpoint',
    'pptx' => 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'txt' => 'text/plain',
    'rtf' => 'application/rtf',
    'csv' => 'text/csv',
    'md' => 'text/markdown',
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    'bmp' => 'image/bmp',
    'mp4' || 'm4v' => 'video/mp4',
    'mov' => 'video/quicktime',
    'webm' => 'video/webm',
    'mkv' => 'video/x-matroska',
    'avi' => 'video/x-msvideo',
    '3gp' => 'video/3gpp',
    'flv' => 'video/x-flv',
    'wmv' => 'video/x-ms-wmv',
    'mp3' => 'audio/mpeg',
    'wav' => 'audio/wav',
    'm4a' => 'audio/mp4',
    'aac' => 'audio/aac',
    'ogg' => 'audio/ogg',
    'flac' => 'audio/flac',
    _ => null,
  };
}
