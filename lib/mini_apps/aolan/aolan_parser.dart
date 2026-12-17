import 'dart:convert';

import 'package:enough_convert/gbk.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'aolan_models.dart';

/// 把页面字节按声明的字符集解码；奥蓝桌面端部分页面是 GBK，手机端多为 UTF-8。
String decodeAolanBytes(List<int> bytes, {String? contentType}) {
  if (bytes.isEmpty) return '';
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    return utf8.decode(bytes.sublist(3), allowMalformed: true);
  }
  var charset = _charsetFromContentType(contentType);
  if (charset == null) {
    final head = latin1.decode(
      bytes.length > 4096 ? bytes.sublist(0, 4096) : bytes,
      allowInvalid: true,
    );
    final meta = RegExp(
      r'''charset\s*=\s*["']?\s*([a-zA-Z0-9_-]+)''',
      caseSensitive: false,
    ).firstMatch(head);
    charset = meta?[1]?.toLowerCase();
  }
  final normalized = charset?.toLowerCase().trim();
  if (normalized != null &&
      const {'gbk', 'gb2312', 'gb18030', 'x-gbk'}.contains(normalized)) {
    return const GbkDecoder(allowInvalid: true).convert(bytes);
  }
  if (normalized == 'utf-8' || normalized == 'utf8') {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return const GbkDecoder(allowInvalid: true).convert(bytes);
    }
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return const GbkDecoder(allowInvalid: true).convert(bytes);
  }
}

String? _charsetFromContentType(String? contentType) {
  if (contentType == null) return null;
  final match = RegExp(
    r'''charset\s*=\s*["']?\s*([a-zA-Z0-9_-]+)''',
    caseSensitive: false,
  ).firstMatch(contentType);
  return match?[1];
}

/// 折叠空白与不换行空格，得到单行文本。
String normalizeAolanText(String? raw) => (raw ?? '')
    .replaceAll('\u00a0', ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// 把奥蓝 `down2(...)` 里的百分号编码文件名还原为可读名称；编码不完整时保留原文。
String _decodeAolanAttachmentFileName(String raw) {
  var value = raw.trim();
  if (value.isEmpty) return '';
  if (value.contains('%')) {
    try {
      final decoded = Uri.decodeComponent(value);
      if (!decoded.contains('\uFFFD')) value = decoded;
    } catch (_) {
      // 不完整的百分号编码或非 UTF-8 字节时保留原字符串。
    }
  }
  return normalizeAolanText(value);
}

/// 从 `<meta http-equiv="refresh">` 中解析跳转目标。
String? aolanMetaRefreshTarget(String html) {
  final meta = RegExp(
    r'''<meta\b[^>]*http-equiv\s*=\s*["']?refresh["']?[^>]*>''',
    caseSensitive: false,
  ).firstMatch(html);
  if (meta == null) return null;
  final content = RegExp(
    r'''content\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))''',
    caseSensitive: false,
  ).firstMatch(meta[0]!);
  final value = content?[1] ?? content?[2] ?? content?[3] ?? '';
  final url = RegExp(
    r'''url\s*=\s*['"]?([^'">\s]+)''',
    caseSensitive: false,
  ).firstMatch(value);
  final target = url?[1]?.trim();
  return target == null || target.isEmpty ? null : target;
}

/// 登录页若只是跳往另一个登录入口的过渡页，返回跳转目标（如
/// `location="/Mobile/login.aspx"`）；普通登录页返回 `null`。
///
/// 奥蓝会根据 User-Agent 把移动端访问 `LOGIN.ASPX` 的响应换成这种跳转页，
/// 它不带验证码图片，需要跟随到真正的登录表单。
String? aolanLoginPageRedirect(String html) {
  final candidates = <String?>[aolanMetaRefreshTarget(html)];
  for (final pattern in <RegExp>[
    RegExp(
      r'''(?:window|top|self|parent)?\.?location(?:\.href)?\s*=\s*['"]([^'"]+)['"]''',
      caseSensitive: false,
    ),
    RegExp(r'''location\.replace\(\s*['"]([^'"]+)['"]''', caseSensitive: false),
  ]) {
    for (final match in pattern.allMatches(html)) {
      candidates.add(match[1]);
    }
  }
  for (final raw in candidates) {
    final target = (raw ?? '').trim();
    if (target.isEmpty) continue;
    final lower = target.toLowerCase();
    if (lower.startsWith('javascript:') || lower.startsWith('#')) continue;
    final uri = Uri.tryParse(target);
    if (uri == null) continue;
    if (!uri.path.toLowerCase().endsWith('login.aspx')) continue;
    return target;
  }
  return null;
}

/// 页面是否为登录页（桌面端或手机端）。
bool isAolanLoginHtml(String html) {
  final doc = html_parser.parse(html);
  if (doc.querySelector('input[name="userbh"]') != null) return true;
  if (doc.querySelector('input[name="pas1s"]') != null) return true;
  final lower = html.toLowerCase();
  return lower.contains('login.aspx') &&
      doc.querySelector('input[type="password"]') != null;
}

/// 提取登录页表单里的隐藏字段（`__VIEWSTATE`、`__VIEWSTATEGENERATOR`、`yxdm` 等）。
Map<String, String> extractAolanLoginFields(String html) {
  final doc = html_parser.parse(html);
  final fields = <String, String>{};
  for (final input in doc.querySelectorAll('input')) {
    final name = (input.attributes['name'] ?? '').trim();
    if (name.isEmpty) continue;
    final type = (input.attributes['type'] ?? 'text').toLowerCase();
    if (type == 'hidden') {
      fields[name] = input.attributes['value'] ?? '';
    }
  }
  return fields;
}

/// 登录页解析结果：隐藏字段、表单提交地址与验证码图片地址。
class AolanLoginPageData {
  const AolanLoginPageData({
    required this.fields,
    this.formAction,
    this.captchaSrc,
  });

  /// 登录表单里的隐藏字段（`__VIEWSTATE`、`yxdm` 等）。
  final Map<String, String> fields;

  /// `<form action="...">` 原文；未声明时为 `null`。
  final String? formAction;

  /// 验证码图片 `src` 原文；未识别到时为 `null`。
  final String? captchaSrc;
}

/// 解析登录页的表单与验证码位置。
AolanLoginPageData parseAolanLoginPage(String html) {
  final doc = html_parser.parse(html);
  final fields = extractAolanLoginFields(html);
  final form = doc.querySelector('form');
  final action = (form?.attributes['action'] ?? '').trim();
  String? captchaSrc;
  final image = doc.querySelector('img#Image1');
  if (image != null) {
    final src = (image.attributes['src'] ?? '').trim();
    if (src.isNotEmpty) captchaSrc = src;
  }
  if (captchaSrc == null) {
    for (final candidate in doc.querySelectorAll('img')) {
      final src = (candidate.attributes['src'] ?? '').trim();
      final lower = src.toLowerCase();
      if (lower.contains('vcode') || lower.contains('code.aspx')) {
        captchaSrc = src;
        break;
      }
    }
  }
  return AolanLoginPageData(
    fields: fields,
    formAction: action.isEmpty ? null : action,
    captchaSrc: captchaSrc,
  );
}

/// 响应页是否已经处于登录后的状态（用于校验会话 Cookie 是否仍有效）。
bool isAolanAuthenticatedPage(String html, {Uri? uri}) {
  if (isAolanLoginHtml(html)) return false;
  if (uri != null) {
    final path = uri.path.toLowerCase();
    if (path.endsWith('/login.aspx') || path == '/login.aspx') return false;
  }
  final lower = html.toLowerCase();
  if (lower.contains('欢迎你') ||
      lower.contains('注销链接') ||
      lower.contains('/message/default.aspx') ||
      lower.contains('/txxm/default.aspx') ||
      lower.contains('logout.aspx') ||
      lower.contains('exit.aspx')) {
    return true;
  }
  if (uri != null) {
    final path = uri.path.toLowerCase();
    if (path.endsWith('/default.aspx') ||
        path.endsWith('/first.aspx') ||
        path.contains('syssz') ||
        path.startsWith('/mobile/')) {
      return true;
    }
  }
  final doc = html_parser.parse(html);
  return doc.querySelectorAll('a').any((anchor) {
    final text = normalizeAolanText(anchor.text);
    return text.contains('注销') || text.contains('退出');
  });
}

/// 从登录失败响应中提取可展示给用户的错误文本；强制改密提示不算登录失败。
String? extractAolanLoginError(String html) {
  final doc = html_parser.parse(html);
  final messages = <String>[];
  final hidden = doc.querySelector('input[name="cw"]');
  final cw = normalizeAolanText(hidden?.attributes['value'] ?? '');
  if (cw.isNotEmpty) messages.add(cw);
  final wlogin = normalizeAolanText(doc.querySelector('#wlogin')?.text);
  if (wlogin.isNotEmpty) messages.add(wlogin);
  for (final match in RegExp(
    r'''alert\s*\(\s*(['"])(.*?)\1\s*\)''',
    caseSensitive: false,
    dotAll: true,
  ).allMatches(html)) {
    final text = normalizeAolanText(match[2]);
    if (text.isNotEmpty) messages.add(text);
  }
  for (final message in messages) {
    if (message.contains('无效用户名') || message.contains('无效验证码')) continue;
    if (message.contains('初始密码') ||
        message.contains('重新设置密码') ||
        message.contains('修改密码') ||
        message.contains('请设置密码')) {
      continue;
    }
    return message;
  }
  return null;
}

/// 提取当前页第一个表单的可提交字段快照。
Map<String, String> extractAolanFormFields(dom.Document doc) {
  final fields = <String, String>{};
  final form = doc.querySelector('form');
  final scope = form ?? doc.documentElement;
  if (scope == null) return fields;
  for (final element in scope.querySelectorAll('input, select, textarea')) {
    final name = (element.attributes['name'] ?? '').trim();
    if (name.isEmpty) continue;
    final tag = element.localName;
    if (tag == 'input') {
      final type = (element.attributes['type'] ?? 'text').toLowerCase();
      if (const {'button', 'submit', 'reset', 'image', 'file'}.contains(type)) {
        continue;
      }
      if (type == 'checkbox' || type == 'radio') {
        if (!element.attributes.containsKey('checked')) continue;
        fields[name] = element.attributes['value'] ?? 'on';
      } else {
        fields[name] = element.attributes['value'] ?? '';
      }
    } else if (tag == 'select') {
      final options = element.querySelectorAll('option');
      dom.Element? selected;
      for (final option in options) {
        if (option.attributes.containsKey('selected')) {
          selected = option;
          break;
        }
      }
      selected ??= options.isNotEmpty ? options.first : null;
      if (selected != null) {
        fields[name] =
            selected.attributes['value'] ?? normalizeAolanText(selected.text);
      }
    } else if (tag == 'textarea') {
      fields[name] = element.text;
    }
  }
  return fields;
}

const _knownAnnouncementCategories = [
  '最新信息',
  '教育管理',
  '助困贷补',
  '奖学金',
  '心理健康',
  '就业辅导',
  '青春角落',
  '校园新闻',
  '创业指南',
  '学院公告',
  '年级提示',
];

final _dateCellPattern = RegExp(r'^20\d{2}[-/.]\d{1,2}[-/.]\d{1,2}$');

List<dom.Element> _directCells(dom.Element row) => row.children
    .where((child) => child.localName == 'td' || child.localName == 'th')
    .toList();

String _elementTextOrValue(dom.Element? element) {
  if (element == null) return '';
  if (element.localName == 'input' || element.localName == 'select') {
    return normalizeAolanText(element.attributes['value'] ?? element.text);
  }
  return normalizeAolanText(element.text);
}

bool _sameUrl(String first, Uri second) {
  final a = Uri.tryParse(first);
  if (a == null) return false;
  if (a.host.isNotEmpty && a.host.toLowerCase() != second.host.toLowerCase()) {
    return false;
  }
  if (a.path != second.path) return false;
  final aQuery = a.queryParameters;
  final bQuery = second.queryParameters;
  if (aQuery.length != bQuery.length) return false;
  for (final entry in aQuery.entries) {
    if (bQuery[entry.key] != entry.value) return false;
  }
  return true;
}

AolanCategory? _categoryFromElement(
  dom.Element element,
  String label,
  Uri requestUrl,
) {
  final href = (element.attributes['href'] ?? '').trim();
  final onclick = (element.attributes['onclick'] ?? '').trim();
  final source = '$href $onclick';
  // 信息汇总页分类链接：javascript:xzdm("", "1", "0001", "教育管理")
  // JS 会把四个参数依次写入 y_xdm / y_yhdj / y_stfldm / y_cxy，
  // 置 xzbz=1 后直接提交表单，不使用 __EVENTTARGET。
  for (final args in _parseJsCalls(source, const ['xzdm(', 'xzdm2('])) {
    if (args.length < 4) continue;
    if (normalizeAolanText(args[3]).isEmpty) continue;
    return AolanCategory(
      label: label,
      xzdm: true,
      yXdm: args[0].trim(),
      yYhdj: args[1].trim(),
      yStfldm: args[2].trim(),
    );
  }
  final postback = RegExp(
    r'''__doPostBack\(\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]*)['"]\s*\)''',
  ).firstMatch(source);
  if (postback != null) {
    return AolanCategory(
      label: label,
      eventTarget: postback[1],
      eventArgument: postback[2] ?? '',
    );
  }
  String? candidate;
  if (href.isNotEmpty &&
      !href.toLowerCase().startsWith('javascript:') &&
      !href.startsWith('#')) {
    candidate = href;
  } else {
    final source = href.startsWith('javascript:') ? href : onclick;
    final match = RegExp(
      r'''(?:location(?:\.href)?\s*=\s*|location\.replace\(\s*|window\.open\(\s*)?['"]([^'"]*(?:default\.aspx|cxyxs\.aspx)[^'"]*|/[^'"]*\.aspx[^'"]*)['"]''',
      caseSensitive: false,
    ).firstMatch(source);
    candidate = match?[1];
  }
  if (candidate == null || candidate.isEmpty) return null;
  final resolved = requestUrl.resolve(candidate);
  if (!resolved.hasScheme ||
      (resolved.scheme != 'http' && resolved.scheme != 'https')) {
    return null;
  }
  if (resolved.host.toLowerCase() != requestUrl.host.toLowerCase()) return null;
  return AolanCategory(label: label, url: resolved.toString());
}

List<AolanCategory> _parseCategories(
  dom.Document doc,
  Uri requestUrl,
  List<AolanCategory> fallback,
) {
  final categories = <AolanCategory>[];
  final seen = <String>{};
  for (final element in doc.querySelectorAll('a, [onclick]')) {
    final label = normalizeAolanText(element.text);
    if (!_knownAnnouncementCategories.contains(label)) continue;
    if (!seen.add(label)) continue;
    final category = _categoryFromElement(element, label, requestUrl);
    if (category != null) categories.add(category);
  }
  if (categories.isEmpty) return fallback;
  return categories;
}

String? _urlFromAttribute(String raw, Uri requestUrl, RegExp pattern) {
  if (raw.trim().isEmpty) return null;
  final match = pattern.firstMatch(raw);
  if (match == null) return null;
  var value = match[0]!.trim();
  // 信息汇总页在 /message/ 下，但公告详情位于站点根路径 /cxyxs.aspx，
  // 相对写法统一提升到站点根，避免误拼成 /message/cxyxs.aspx。
  final withoutDot = value.replaceFirst(RegExp(r'^\./'), '');
  if (withoutDot.toLowerCase().startsWith('cxyxs.aspx')) {
    value = '/$withoutDot';
  }
  final resolved = requestUrl.resolve(value);
  if (!resolved.hasScheme ||
      (resolved.scheme != 'http' && resolved.scheme != 'https')) {
    return null;
  }
  if (resolved.host.toLowerCase() != requestUrl.host.toLowerCase()) return null;
  return resolved.toString();
}

String? _detailUrlFromRow(dom.Element row, Uri requestUrl, String? date) {
  final cxyxsPattern = RegExp(
    r'''(?:\.[\\/]|\.\.[\\/]|/)?(?:mobile/)?cxyxs\.aspx\?[^'"\s)>]+''',
    caseSensitive: false,
  );
  final idParamPattern = RegExp(r'''[?&]id=(\d+)''', caseSensitive: false);
  final year = date != null && date.length >= 4 ? date.substring(0, 4) : null;
  String? fromRaw(String raw) {
    final direct = _urlFromAttribute(raw, requestUrl, cxyxsPattern);
    if (direct != null) return direct;
    if (raw.contains('cxyxs.aspx') || raw.contains('xzdm(')) {
      final id = idParamPattern.firstMatch(raw)?[1];
      if (id != null && id.isNotEmpty) {
        final suffix = year != null && RegExp(r'^20\d{2}$').hasMatch(year)
            ? '&year=$year'
            : '';
        return requestUrl.resolve('/cxyxs.aspx?id=$id$suffix').toString();
      }
      if (raw.contains('xzdm(') || raw.contains('xzdm2(')) {
        for (final args in _parseJsCalls(raw, const ['xzdm(', 'xzdm2('])) {
          final first = args.isNotEmpty ? args.first.trim() : '';
          if (RegExp(r'^\d+$').hasMatch(first) && first != '0') {
            final suffix = year != null && RegExp(r'^20\d{2}$').hasMatch(year)
                ? '&year=$year'
                : '';
            return requestUrl
                .resolve('/cxyxs.aspx?id=$first$suffix')
                .toString();
          }
        }
      }
    }
    return null;
  }

  for (final anchor in row.querySelectorAll('a')) {
    final result =
        fromRaw(anchor.attributes['href'] ?? '') ??
        fromRaw(anchor.attributes['onclick'] ?? '');
    if (result != null) return result;
  }
  for (final element in row.querySelectorAll('[onclick]')) {
    final result = fromRaw(element.attributes['onclick'] ?? '');
    if (result != null) return result;
  }
  return null;
}

/// 解析 `/message/default.aspx`（及其筛选、年度、翻页响应）。
AolanAnnouncementPage parseAolanAnnouncementList(
  String html, {
  required Uri requestUrl,
  String? categoryLabel,
  List<AolanCategory> fallbackCategories = const [],
  List<String> fallbackYears = const [],
  String? fallbackYear,
}) {
  final doc = html_parser.parse(html);
  final formFields = extractAolanFormFields(doc);
  final categories = _parseCategories(doc, requestUrl, fallbackCategories);
  var resolvedUrl = requestUrl;
  if (categories.isNotEmpty) {
    // 分类切换后如果服务器跳到了规范化地址，用最终地址做后续翻页。
    final redirected = categories.where((c) => c.url != null).isNotEmpty;
    if (!redirected) resolvedUrl = requestUrl;
  }

  final yearSelect = doc.querySelector('select[name="year_xz"]');
  final years = <String>[];
  String selectedYear = '';
  if (yearSelect != null) {
    for (final option in yearSelect.querySelectorAll('option')) {
      final value = (option.attributes['value'] ?? '').trim();
      final label = value.isNotEmpty ? value : normalizeAolanText(option.text);
      if (label.isEmpty) continue;
      if (!years.contains(label)) years.add(label);
      if (selectedYear.isEmpty && option.attributes.containsKey('selected')) {
        selectedYear = label;
      }
    }
  }
  if (selectedYear.isEmpty) {
    selectedYear = (formFields['year_xz'] ?? '').trim();
  }
  if (years.isEmpty) {
    years.addAll(fallbackYears);
  }
  if (selectedYear.isEmpty && years.isNotEmpty) selectedYear = years.first;
  if (selectedYear.isEmpty && fallbackYear != null) selectedYear = fallbackYear;
  if (selectedYear.isNotEmpty && years.isEmpty) years.add(selectedYear);

  String selectedCategory = categoryLabel ?? '';
  if (selectedCategory.isEmpty) {
    for (final category in categories) {
      if (category.url != null && _sameUrl(category.url!, resolvedUrl)) {
        selectedCategory = category.label;
        break;
      }
    }
  }
  if (selectedCategory.isEmpty) {
    selectedCategory = categories.any((c) => c.label == '最新信息')
        ? '最新信息'
        : (categories.isNotEmpty ? categories.first.label : '最新信息');
  }

  final items = <AolanAnnouncementItem>[];
  final seenItems = <String>{};
  for (final row in doc.querySelectorAll('tr')) {
    if (row.querySelector('tr') != null) continue;
    final cells = _directCells(row);
    if (cells.length < 2) continue;
    final texts = cells.map((cell) => normalizeAolanText(cell.text)).toList();
    final dateIndex = texts.lastIndexWhere(
      (text) => _dateCellPattern.hasMatch(text),
    );
    if (dateIndex <= 0) continue;
    final date = texts[dateIndex];
    var titleIndex = -1;
    for (var i = 0; i < dateIndex; i++) {
      if (texts[i].isEmpty) continue;
      if (RegExp(r'^\d+$').hasMatch(texts[i])) continue;
      if (cells[i].querySelector('a') != null) {
        titleIndex = i;
        break;
      }
      if (titleIndex < 0) titleIndex = i;
    }
    if (titleIndex < 0) continue;
    final title = texts[titleIndex];
    if (title.isEmpty) continue;
    final detailUrl = _detailUrlFromRow(row, requestUrl, date);
    if (!seenItems.add('$title|$date')) continue;
    items.add(
      AolanAnnouncementItem(title: title, date: date, detailUrl: detailUrl),
    );
    if (items.length >= 200) break;
  }

  final currentPage = (int.tryParse((formFields['ym'] ?? '').trim()) ?? 1)
      .clamp(1, 9999);
  final pageCountText = _elementTextOrValue(doc.querySelector('#PageCount'));
  var totalPages =
      int.tryParse(pageCountText.replaceAll(RegExp(r'\D'), '')) ?? 0;
  String? nextTarget;
  String? prevTarget;
  var numericMax = 0;
  for (final anchor in doc.querySelectorAll('a')) {
    final text = normalizeAolanText(anchor.text);
    final raw =
        '${anchor.attributes['href'] ?? ''} ${anchor.attributes['onclick'] ?? ''}';
    final target = RegExp(r'''__doPostBack\(\s*['"]([^'"]+)['"]''')
        .firstMatch(raw)?[1];
    if (target == null) continue;
    if (text.contains('下一页') || text == '下页' || text == '>') {
      nextTarget ??= target;
    } else if (text.contains('上一页') || text == '上页' || text == '<') {
      prevTarget ??= target;
    } else {
      final number = int.tryParse(text);
      if (number != null && number > numericMax && number < 10000) {
        numericMax = number;
      }
    }
  }
  if (totalPages <= 0) {
    totalPages = numericMax > 0 ? numericMax : 1;
    if (nextTarget != null && totalPages <= currentPage) {
      totalPages = currentPage + 1;
    }
  }
  if (totalPages < currentPage) totalPages = currentPage;

  final bodyText = normalizeAolanText(doc.body?.text ?? '');
  final countMatch = RegExp(r'共\s*(\d+)\s*(?:条|篇|项|个|份)').firstMatch(bodyText);
  final totalCount = countMatch == null ? null : int.tryParse(countMatch[1]!);

  return AolanAnnouncementPage(
    items: items,
    categories: categories,
    years: years,
    selectedCategory: selectedCategory,
    selectedYear: selectedYear,
    page: currentPage,
    totalPages: totalPages,
    totalCount: totalCount,
    requestUrl: resolvedUrl.toString(),
    formFields: formFields,
    nextTarget: nextTarget,
    prevTarget: prevTarget,
  );
}

/// 解析公告详情 `/cxyxs.aspx?id=...`。
AolanAnnouncementDetail parseAolanAnnouncementDetail(
  String html, {
  required Uri requestUrl,
}) {
  final doc = html_parser.parse(html);
  final bt = doc.querySelector('#bt');
  final dataList = doc.querySelector('#MyDataList');
  final nr = doc.querySelector('#nr');
  final timeElement = normalizeAolanText(doc.querySelector('#tjsj')?.text);
  String title = normalizeAolanText(bt?.text);
  if (title.isEmpty) {
    title = normalizeAolanText(doc.querySelector('h1, h2')?.text);
  }
  if (title.isEmpty) {
    title = _cleanDocumentTitle(doc.querySelector('title')?.text);
  }

  final attachmentDrafts =
      <({String name, String? fileArgument, String? directUrl})>[];
  final seenAttachmentDrafts = <String>{};
  void addAttachmentDraft(
    String rawName, {
    String? fileArgument,
    String? directUrl,
  }) {
    final cleaned = normalizeAolanText(rawName);
    if (cleaned.isEmpty) return;
    final key = '$cleaned\u0000${fileArgument ?? ''}\u0000${directUrl ?? ''}';
    if (!seenAttachmentDrafts.add(key)) return;
    attachmentDrafts.add((
      name: cleaned,
      fileArgument: fileArgument,
      directUrl: directUrl,
    ));
  }

  final downloadPattern = RegExp(r'''down2\(\s*(['"])(.*?)\1''', dotAll: true);
  String? resolveDirectAttachment(String rawHref) {
    final trimmed = rawHref.trim();
    if (trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('#') || lower.startsWith('javascript:')) return null;
    try {
      final resolved = requestUrl.resolve(trimmed);
      if ((resolved.scheme != 'http' && resolved.scheme != 'https') ||
          resolved.host.toLowerCase() != requestUrl.host.toLowerCase() ||
          resolved.port != requestUrl.port) {
        return null;
      }
      final pathLower = resolved.path.toLowerCase();
      if (pathLower.endsWith('.aspx') && !pathLower.endsWith('/aldfdnf.aspx')) {
        return null;
      }
      return resolved.toString();
    } on FormatException {
      return null;
    }
  }

  if (dataList != null) {
    for (final element in dataList.querySelectorAll('a, [onclick]')) {
      final onclick = element.attributes['onclick'] ?? '';
      final match = downloadPattern.firstMatch(onclick);
      final fileArgument = match?[2];
      final directUrl = fileArgument == null
          ? resolveDirectAttachment(element.attributes['href'] ?? '')
          : null;
      var label = normalizeAolanText(element.text);
      if (label.isEmpty && fileArgument != null) {
        label = _decodeAolanAttachmentFileName(fileArgument);
      }
      if (label.isEmpty && directUrl != null) {
        final segments = Uri.tryParse(directUrl)?.pathSegments ?? const [];
        if (segments.isNotEmpty) {
          label = _decodeAolanAttachmentFileName(segments.last);
        }
      }
      addAttachmentDraft(
        label,
        fileArgument: fileArgument,
        directUrl: directUrl,
      );
    }
  }

  List<AolanAttachment> buildAttachments(String? publishTime) {
    final rawYear =
        RegExp(r'(20\d{2})').firstMatch(timeElement)?[1] ??
        RegExp(r'(20\d{2})').firstMatch(publishTime ?? '')?[1] ??
        requestUrl.queryParameters['year'];
    final year = rawYear != null && RegExp(r'^20\d{2}$').hasMatch(rawYear)
        ? rawYear
        : null;
    final result = <AolanAttachment>[];
    final seen = <String>{};
    for (final draft in attachmentDrafts) {
      String? downloadUrl;
      final fileArgument = draft.fileArgument;
      if (fileArgument != null && fileArgument.isNotEmpty && year != null) {
        try {
          final resolved = requestUrl.resolve(
            '/aldfdnf.aspx?lx=st&ylx=$year&file=$fileArgument',
          );
          if (resolved.host.toLowerCase() == requestUrl.host.toLowerCase() &&
              resolved.port == requestUrl.port) {
            downloadUrl = resolved.toString();
          }
        } on FormatException {
          downloadUrl = null;
        }
      } else if (draft.directUrl != null) {
        downloadUrl = draft.directUrl;
      }
      final key = '${draft.name}\u0000${downloadUrl ?? ''}';
      if (!seen.add(key)) continue;
      result.add(AolanAttachment(name: draft.name, downloadUrl: downloadUrl));
    }
    return result;
  }

  dom.Element? root;
  if (bt != null) {
    dom.Element? cursor = bt.parent;
    dom.Element? nearestTable;
    while (cursor != null) {
      if (cursor.localName == 'table') {
        nearestTable ??= cursor;
        if (dataList == null || cursor.contains(dataList)) {
          root = cursor;
          break;
        }
      }
      cursor = cursor.parent;
    }
    root ??= nearestTable;
  }
  root ??= dataList?.parent ?? doc.body ?? doc.documentElement;
  if (root == null) {
    return AolanAnnouncementDetail(
      title: title.isEmpty ? '公告详情' : title,
      publishTime: '',
      body: '',
      attachments: buildAttachments(null),
    );
  }

  var rootText = normalizeAolanText(root.text);
  final timeMatch = RegExp(
    r'(?:时间|发布日期|发布时间|日期)\s*[:：]\s*(20\d{2}[-/年]\d{1,2}[-/月]\d{1,2}日?(?:\s*\d{1,2}:\d{2})?)',
  ).firstMatch(rootText);
  var publishTime = timeElement.isNotEmpty
      ? timeElement
      : (timeMatch?[1] ?? '');
  if (publishTime.isEmpty) {
    final date = RegExp(
      r'(20\d{2}[-/年]\d{1,2}[-/月]\d{1,2}日?(?:\s*\d{1,2}:\d{2})?)',
    ).firstMatch(rootText);
    publishTime = date?[1] ?? '';
  }

  final timeLine = RegExp(r'^(?:时间|发布日期|发布时间|日期)\s*[:：]');
  const chromeLines = {'添加收藏', '设置密码', '注销登录', '首页', '返回', '关闭窗口', '打印本页'};
  final skip = <dom.Element>{?bt, ?dataList};
  final nrLines = nr == null
      ? const <String>[]
      : _cleanReadableLines(_collectReadableText(nr));
  var lines = nrLines.isNotEmpty
      ? nrLines
      : _cleanReadableLines(_collectReadableText(root, skip: skip))
            .where(
              (line) =>
                  line != title &&
                  !timeLine.hasMatch(line) &&
                  !chromeLines.contains(line) &&
                  !line.startsWith('欢迎你'),
            )
            .toList();
  if (nrLines.isEmpty && lines.isEmpty && root != doc.body) {
    rootText = normalizeAolanText(doc.body?.text ?? '');
    lines =
        _cleanReadableLines(_collectReadableText(doc.body ?? root, skip: skip))
            .where(
              (line) =>
                  line != title &&
                  !timeLine.hasMatch(line) &&
                  !chromeLines.contains(line) &&
                  !line.startsWith('欢迎你') &&
                  !line.contains('信息汇总'),
            )
            .toList();
  }
  if (publishTime.isEmpty) {
    final date = RegExp(
      r'(20\d{2}[-/年]\d{1,2}[-/月]\d{1,2}日?(?:\s*\d{1,2}:\d{2})?)',
    ).firstMatch(rootText);
    publishTime = date?[1] ?? '';
  }
  return AolanAnnouncementDetail(
    title: title.isEmpty ? '公告详情' : title,
    publishTime: publishTime,
    body: lines.join('\n'),
    attachments: buildAttachments(publishTime),
  );
}

String _cleanDocumentTitle(String? raw) {
  var title = normalizeAolanText(raw);
  if (title.isEmpty) return '';
  final parts = title.split(RegExp(r'\s*[-_|｜]\s*'));
  if (parts.isNotEmpty) title = parts.first.trim();
  if (title.contains('奥蓝学生管理信息系统')) return '';
  return title;
}

/// 递归收集可读文本：块级元素换行，单元格补空格，跳过脚本和指定子树。
String _collectReadableText(
  dom.Element root, {
  Set<dom.Element> skip = const {},
}) {
  final buffer = StringBuffer();
  const skippedTags = {
    'script',
    'style',
    'noscript',
    'select',
    'option',
    'input',
    'textarea',
    'button',
  };
  const blockTags = {
    'p',
    'div',
    'tr',
    'li',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'table',
    'ul',
    'ol',
    'center',
    'section',
    'article',
  };
  void walk(dom.Node node) {
    if (node is dom.Text) {
      buffer.write(
        node.text
            .replaceAll('\u00a0', ' ')
            .replaceAll(RegExp(r'[ \t\r\n]+'), ' '),
      );
      return;
    }
    if (node is! dom.Element) return;
    if (skip.contains(node)) return;
    final tag = node.localName ?? '';
    if (skippedTags.contains(tag)) return;
    if (tag == 'br') {
      buffer.write('\n');
      return;
    }
    final isBlock = blockTags.contains(tag);
    if (isBlock) buffer.write('\n');
    for (final child in node.nodes) {
      walk(child);
    }
    if (isBlock) {
      buffer.write('\n');
    } else if (tag == 'td' || tag == 'th') {
      buffer.write(' ');
    }
  }

  walk(root);
  return buffer.toString();
}

List<String> _cleanReadableLines(String raw) {
  final lines = <String>[];
  for (final part in raw.split('\n')) {
    final line = part
        .replaceAll('\u00a0', ' ')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .trim();
    if (line.isEmpty) continue;
    if (lines.isNotEmpty && lines.last == line) continue;
    lines.add(line);
  }
  return lines;
}

/// 解析首页「我的消息」里的 `xzdm('0','标题 辅导员审批意见:意见','','时间','mess_km')`。
List<AolanMessage> parseAolanMessages(String html) {
  final doc = html_parser.parse(html);
  final messages = <AolanMessage>[];
  final seen = <String>{};
  for (final element in doc.querySelectorAll('[onclick]')) {
    final onclick = element.attributes['onclick'] ?? '';
    if (!onclick.contains('xzdm(') && !onclick.contains('xzdm2(')) continue;
    for (final args in _parseJsCalls(onclick, const ['xzdm(', 'xzdm2('])) {
      if (args.length < 2) continue;
      final content = args[1];
      if (content.trim().isEmpty) continue;
      final time = args.length > 3 ? normalizeAolanText(args[3]) : '';
      final km = args.length > 4 ? args[4] : '';
      final id = args.first.trim();
      final looksMessage =
          km.toLowerCase().contains('mess') ||
          content.contains('审批意见') ||
          content.contains('辅导员') ||
          (id == '0' && time.isNotEmpty);
      if (!looksMessage) continue;
      final split =
          RegExp(r'辅导员审批意见\s*[:：]?\s*').firstMatch(content) ??
          RegExp(r'(?:审批|审核)意见\s*[:：]\s*').firstMatch(content);
      String title;
      String opinion;
      if (split != null) {
        title = normalizeAolanText(content.substring(0, split.start));
        opinion = normalizeAolanText(content.substring(split.end));
      } else {
        title = normalizeAolanText(content);
        opinion = '';
      }
      if (title.isEmpty) title = normalizeAolanText(element.text);
      if (title.isEmpty) continue;
      if (!seen.add('$title|$opinion|$time')) continue;
      messages.add(AolanMessage(title: title, opinion: opinion, time: time));
    }
  }
  return messages;
}

/// 解析极简 JS 函数调用的字符串参数，支持单双引号与反斜杠转义。
List<List<String>> _parseJsCalls(String source, List<String> names) {
  final results = <List<String>>[];
  var index = 0;
  while (index < source.length) {
    var found = -1;
    String? name;
    for (final candidate in names) {
      final position = source.indexOf(candidate, index);
      if (position >= 0 && (found < 0 || position < found)) {
        found = position;
        name = candidate;
      }
    }
    if (found < 0 || name == null) break;
    var cursor = found + name.length;
    final args = <String>[];
    final buffer = StringBuffer();
    String? quote;
    var inArg = false;
    var closed = false;
    for (; cursor < source.length; cursor++) {
      final char = source[cursor];
      if (quote != null) {
        if (char == '\\' && cursor + 1 < source.length) {
          final next = source[cursor + 1];
          cursor++;
          switch (next) {
            case 'n':
              buffer.write('\n');
            case 'r':
              buffer.write('\r');
            case 't':
              buffer.write('\t');
            default:
              buffer.write(next);
          }
          continue;
        }
        if (char == quote) {
          quote = null;
          continue;
        }
        buffer.write(char);
        continue;
      }
      if (char == "'" || char == '"') {
        quote = char;
        inArg = true;
        continue;
      }
      if (char == ',') {
        args.add(buffer.toString().trim());
        buffer.clear();
        inArg = false;
        continue;
      }
      if (char == ')') {
        final last = buffer.toString().trim();
        if (inArg || last.isNotEmpty || args.isNotEmpty) args.add(last);
        closed = true;
        cursor++;
        break;
      }
      if (char.trim().isNotEmpty) {
        buffer.write(char);
        inArg = true;
      }
    }
    if (closed) results.add(args);
    index = cursor;
  }
  return results;
}

/// 解析手机版学生证 `/mobile/dzxsz.aspx`。
AolanStudentCard parseAolanStudentCard(String html, {required Uri requestUrl}) {
  final doc = html_parser.parse(html);
  String pick(String id, List<String> labels) {
    final direct = normalizeAolanText(doc.querySelector('#$id')?.text);
    if (direct.isNotEmpty) return direct;
    return _valueByLabel(doc, labels);
  }

  final photo = doc.querySelector('img#Image1') ?? doc.querySelector('img');
  final source = (photo?.attributes['src'] ?? '').trim();
  String? photoUrl;
  if (source.isNotEmpty) {
    final resolved = requestUrl.resolve(source);
    if ((resolved.scheme == 'http' || resolved.scheme == 'https') &&
        resolved.host.toLowerCase() == requestUrl.host.toLowerCase()) {
      photoUrl = resolved.toString();
    }
  }
  return AolanStudentCard(
    college: pick('xdm', const ['学院', '院系', '院（系）']),
    className: pick('bjhm', const ['班级']),
    studentId: pick('xh', const ['学号']),
    name: pick('xm', const ['姓名']),
    dorm: pick('sshm', const ['宿舍', '宿舍号']),
    photoUrl: photoUrl,
  );
}

String _valueByLabel(dom.Document doc, List<String> labels) {
  for (final row in doc.querySelectorAll('tr')) {
    if (row.querySelector('tr') != null) continue;
    final cells = _directCells(row);
    if (cells.length < 2) continue;
    final first = _textWithoutControls(cells.first)
        .replaceAll(RegExp(r'[:：\s]+$'), '')
        .trim();
    if (!labels.contains(first)) continue;
    for (final cell in cells.skip(1)) {
      final value = _textWithoutControls(cell);
      if (value.isNotEmpty) return value;
    }
  }
  return '';
}

String _textWithoutControls(dom.Element element) {
  final buffer = StringBuffer();
  const skipped = {
    'script',
    'style',
    'noscript',
    'select',
    'option',
    'input',
    'textarea',
    'button',
  };
  void walk(dom.Node node) {
    if (node is dom.Text) {
      buffer.write(node.text);
      return;
    }
    if (node is! dom.Element) return;
    final tag = node.localName ?? '';
    if (skipped.contains(tag)) return;
    if (tag == 'br') {
      buffer.write(' ');
      return;
    }
    for (final child in node.nodes) {
      walk(child);
    }
  }

  walk(element);
  return normalizeAolanText(buffer.toString());
}

List<String> _controlValues(dom.Element scope) {
  final values = <String>[];
  for (final element in scope.querySelectorAll('input, select, textarea')) {
    final tag = element.localName;
    if (tag == 'input') {
      final type = (element.attributes['type'] ?? 'text').toLowerCase();
      if (const {
        'hidden',
        'button',
        'submit',
        'reset',
        'image',
        'file',
      }.contains(type)) {
        continue;
      }
      if (type == 'checkbox' || type == 'radio') {
        if (element.attributes.containsKey('checked')) {
          final value = (element.attributes['value'] ?? '').trim();
          values.add(value.isEmpty || value == 'on' ? '是' : value);
        }
      } else {
        final value = normalizeAolanText(element.attributes['value'] ?? '');
        if (value.isNotEmpty) values.add(value);
      }
    } else if (tag == 'select') {
      final options = element.querySelectorAll('option');
      dom.Element? selected;
      for (final option in options) {
        if (option.attributes.containsKey('selected')) {
          selected = option;
          break;
        }
      }
      selected ??= options.isNotEmpty ? options.first : null;
      if (selected != null) {
        final text = normalizeAolanText(selected.text);
        final value = text.isNotEmpty
            ? text
            : normalizeAolanText(selected.attributes['value'] ?? '');
        if (value.isNotEmpty) values.add(value);
      }
    } else if (tag == 'textarea') {
      final value = normalizeAolanText(element.text);
      if (value.isNotEmpty) values.add(value);
    }
  }
  return values;
}

List<String> _dedupeValues(Iterable<String> values) {
  final result = <String>[];
  for (final value in values) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) continue;
    if (!result.contains(trimmed)) result.add(trimmed);
  }
  return result;
}

/// 解析手机版只读表单（基本信息、申请状态），保持页面上的「项目 / 原值 / 申报值」结构。
AolanFormPage parseAolanFormPage(
  String html, {
  required Uri requestUrl,
  String? fallbackTitle,
}) {
  final doc = html_parser.parse(html);
  final body = doc.body ?? doc.documentElement;
  final pageText = body == null ? '' : _textWithoutControls(body);
  // 有的页面底部会固定输出「权限没开放,不能使用」（例如限制填写/提交），
  // 但上方仍会展示已填内容或测评指标，因此不能据此丢弃整页数据。
  final permissionMatch = RegExp(r'(?:权限没开放|权限未开放|没有权限|无权使用)[^。；;\n]{0,40}')
      .firstMatch(pageText);
  final unavailable = permissionMatch != null;
  String? notice;
  if (permissionMatch != null) {
    notice = normalizeAolanText(permissionMatch[0]);
    if (notice.isEmpty) notice = '学校暂未开放该功能';
  }
  final rawTitle = normalizeAolanText(
    doc.querySelector('#bt')?.text ?? doc.querySelector('h2')?.text,
  );
  final title = (fallbackTitle != null && fallbackTitle.isNotEmpty)
      ? fallbackTitle
      : (rawTitle.isNotEmpty
            ? rawTitle
            : _cleanDocumentTitle(doc.querySelector('title')?.text));

  final fields = <AolanFormField>[];
  final seenKeys = <String>{};
  for (final block in doc.querySelectorAll('tr[id]')) {
    final id = block.attributes['id'] ?? '';
    if (!id.endsWith('_xs2')) continue;
    final key = id.substring(0, id.length - 4);
    if (key.isEmpty || key.startsWith('yz_') || !seenKeys.add(key)) continue;
    var label = '';
    var original = '';
    final declaredParts = <String>[];
    for (final row in block.querySelectorAll('tr')) {
      if (identical(row, block)) continue;
      final cells = _directCells(row);
      if (cells.length < 2) continue;
      final head = _textWithoutControls(cells.first)
          .replaceAll(RegExp(r'[:：\s]+$'), '')
          .trim();
      if (head == '项目') {
        final value = _textWithoutControls(cells[1]);
        if (value.isNotEmpty) label = value;
      } else if (head == '原值') {
        final parts = cells
            .skip(1)
            .map(_textWithoutControls)
            .where((value) => value.isNotEmpty)
            .toList();
        if (parts.isNotEmpty) original = parts.join(' ');
      } else if (head == '申报值' || head == '状态值') {
        for (final cell in cells.skip(1)) {
          final text = _textWithoutControls(cell);
          if (text.isNotEmpty && text != '—' && text != '-') {
            declaredParts.add(text);
          }
          declaredParts.addAll(_controlValues(cell));
        }
      }
    }
    if (label.isEmpty) {
      // 「我的基本信息」等页面有「学院: 测试学院」这样的单行头字段，
      // 没有「项目 / 申报值」子行，按首个冒号拆成标签与当前值。
      final inline = RegExp(r'^([^:：]{1,20})[:：]\s*(.+)$')
          .firstMatch(_textWithoutControls(block));
      if (inline != null) {
        final inlineLabel = normalizeAolanText(inline[1]);
        final inlineValue = normalizeAolanText(inline[2]);
        if (inlineLabel.isNotEmpty &&
            !inlineLabel.contains('>>') &&
            !inlineLabel.contains('权限')) {
          fields.add(
            AolanFormField(
              key: key,
              label: inlineLabel,
              originalValue: '',
              declaredValue: inlineValue,
            ),
          );
        }
      }
      continue;
    }
    fields.add(
      AolanFormField(
        key: key,
        label: label,
        originalValue: original,
        declaredValue: _dedupeValues(declaredParts).join(' '),
      ),
    );
  }

  if (fields.isEmpty) {
    _parseLooseFormFields(doc, fields);
  }
  if (fields.isEmpty) {
    _parseEvaluationFields(doc, fields);
  }

  final tables = <AolanFormTable>[
    if (fields.isEmpty) ..._parseFallbackTables(doc),
    ?_parseJobTable(doc),
  ];

  if (unavailable && fields.isEmpty && tables.isEmpty) {
    return AolanFormPage(
      title: title.isEmpty ? '申请状态' : title,
      available: false,
      notice: notice,
      fields: const [],
      tables: const [],
    );
  }

  String? emptyNotice = notice;
  if (fields.isEmpty && tables.isEmpty && emptyNotice == null) {
    emptyNotice = '暂无可展示内容，可能尚未填写或提交申请';
  }
  return AolanFormPage(
    title: title.isEmpty ? '申请状态' : title,
    available: true,
    notice: emptyNotice,
    fields: List.unmodifiable(fields),
    tables: List.unmodifiable(tables),
  );
}

/// 解析辅导员评测、班主任测评这类「序号 / 测评要点 / 评分」打分页。
///
/// 页面每项指标是直接三列的 `tr[id$="_xs2"]`，评分在嵌套输入框中；
/// 末尾还包含「意见与建议」文本域和「总分」只读输入框，一并转为只读字段。
void _parseEvaluationFields(dom.Document doc, List<AolanFormField> output) {
  final rows = <(String, dom.Element)>[];
  for (final row in doc.querySelectorAll(r'tr[id$="_xs2"]')) {
    final id = row.attributes['id'] ?? '';
    final key = id.substring(0, id.length - 4);
    if (key.isEmpty) continue;
    final cells = _directCells(row);
    if (cells.length < 3) continue;
    final serial = _textWithoutControls(cells[0]);
    final label = _textWithoutControls(cells[1]);
    if (label.isEmpty || !RegExp(r'^\d+$').hasMatch(serial)) continue;
    final control = cells[2];
    if (control.querySelector('input, textarea, select') == null) continue;
    rows.add((key, row));
  }
  if (rows.isEmpty) return;

  final teacher = _parseEvaluationTeacher(doc);
  if (teacher != null) output.add(teacher);

  for (final (key, row) in rows) {
    final cells = _directCells(row);
    final serial = _textWithoutControls(cells[0]);
    final label = _textWithoutControls(cells[1]);
    final value = _dedupeValues(_controlValues(cells[2])).join(' ');
    output.add(
      AolanFormField(
        key: key,
        label: '$serial $label',
        originalValue: '',
        declaredValue: value,
      ),
    );
  }
}

AolanFormField? _parseEvaluationTeacher(dom.Document doc) {
  final select = doc.querySelector('select#fdyxm');
  if (select != null) {
    final options = select.querySelectorAll('option');
    dom.Element? selected;
    for (final option in options) {
      if (option.attributes.containsKey('selected')) {
        selected = option;
        break;
      }
    }
    selected ??= options.isNotEmpty ? options.first : null;
    final name = selected == null
        ? ''
        : normalizeAolanText(
            (selected.text).isNotEmpty
                ? selected.text
                : (selected.attributes['value'] ?? ''),
          );
    if (name.isNotEmpty) {
      return AolanFormField(
        key: 'fdyxm',
        label: '辅导员',
        originalValue: '',
        declaredValue: name,
      );
    }
  }
  for (final element in doc.querySelectorAll('td, span, div')) {
    final text = _textWithoutControls(element);
    final match = RegExp(r'^(辅导员|班主任)\s*[:：]\s*(\S+)$').firstMatch(text);
    if (match == null) continue;
    final role = match[1]!;
    final name = normalizeAolanText(
      match[2]!.replaceAll(RegExp(r'[,，。;；]+$'), ''),
    );
    if (name.isEmpty || name.length > 20) continue;
    return AolanFormField(
      key: role == '辅导员' ? 'fdyxm' : 'bzrxm',
      label: role,
      originalValue: '',
      declaredValue: name,
    );
  }
  return null;
}

void _parseLooseFormFields(dom.Document doc, List<AolanFormField> output) {
  String? currentLabel;
  var currentOriginal = '';
  final currentDeclared = <String>[];
  var index = 0;
  void flush() {
    final label = currentLabel;
    if (label == null || label.isEmpty) return;
    output.add(
      AolanFormField(
        key: 'field_${index++}',
        label: label,
        originalValue: currentOriginal,
        declaredValue: _dedupeValues(currentDeclared).join(' '),
      ),
    );
    currentLabel = null;
    currentOriginal = '';
    currentDeclared.clear();
  }

  for (final row in doc.querySelectorAll('tr')) {
    if (row.querySelector('tr') != null) continue;
    final cells = _directCells(row);
    if (cells.length < 2) continue;
    final head = _textWithoutControls(cells.first)
        .replaceAll(RegExp(r'[:：\s]+$'), '')
        .trim();
    if (head == '项目') {
      flush();
      currentLabel = _textWithoutControls(cells[1]);
    } else if (head == '原值' && currentLabel != null) {
      final parts = cells
          .skip(1)
          .map(_textWithoutControls)
          .where((value) => value.isNotEmpty)
          .toList();
      if (parts.isNotEmpty) currentOriginal = parts.join(' ');
    } else if ((head == '申报值' || head == '状态值') && currentLabel != null) {
      for (final cell in cells.skip(1)) {
        final text = _textWithoutControls(cell);
        if (text.isNotEmpty && text != '—' && text != '-') {
          currentDeclared.add(text);
        }
        currentDeclared.addAll(_controlValues(cell));
      }
    }
  }
  flush();
}

/// 解析「岗位应聘」页的岗位招聘表 `#MyDataGrid_xj`。
///
/// 该表没有 `th` 表头，首行是列名，最后一列是「详细 / 我要选择」操作列；
/// 只读页面只保留前 13 列信息，丢弃操作列。行数较多时最多取前 200 行。
AolanFormTable? _parseJobTable(dom.Document doc) {
  final table = doc.querySelector('#MyDataGrid_xj');
  if (table == null) return null;
  final rows = <List<String>>[];
  for (final row in table.querySelectorAll('tr')) {
    if (row.querySelector('tr') != null) continue;
    final cells = _directCells(row);
    if (cells.isEmpty) continue;
    final values = <String>[];
    for (final cell in cells.take(13)) {
      values.add(normalizeAolanText(_textWithoutControls(cell)));
    }
    if (values.every((value) => value.isEmpty)) continue;
    rows.add(values);
    if (rows.length >= 201) break;
  }
  if (rows.length < 2) return null;
  return AolanFormTable(
    headers: List.unmodifiable(rows.first),
    rows: List.unmodifiable(
      rows.skip(1).map((row) => List<String>.unmodifiable(row)),
    ),
  );
}

List<AolanFormTable> _parseFallbackTables(dom.Document doc) {
  final tables = <AolanFormTable>[];
  final seen = <String>{};
  for (final table in doc.querySelectorAll('table')) {
    if (table.id == 'MyDataGrid_xj') continue;
    if (table.querySelector('table') != null) continue;
    final rows = <List<String>>[];
    var hasHeader = false;
    for (final row in table.querySelectorAll('tr')) {
      final cells = _directCells(row);
      if (cells.isEmpty) continue;
      if (row.children.any((child) => child.localName == 'th')) {
        hasHeader = true;
      }
      final values = cells
          .map((cell) => normalizeAolanText(_textWithoutControls(cell)))
          .toList();
      if (values.every((value) => value.isEmpty)) continue;
      if (values.length > 12) continue;
      rows.add(values);
      if (rows.length >= 80) break;
    }
    if (rows.length < 2) continue;
    final flat = rows.expand((row) => row).join('|');
    if (flat.contains('添加收藏') ||
        flat.contains('注销登录') ||
        flat.contains('信息汇总') ||
        flat.contains('我的基本信息')) {
      continue;
    }
    final signature = rows.take(2).map((row) => row.join('|')).join('||');
    if (!seen.add(signature)) continue;
    if (hasHeader) {
      tables.add(
        AolanFormTable(
          headers: List.unmodifiable(rows.first),
          rows: List.unmodifiable(
            rows.skip(1).map((row) => List<String>.unmodifiable(row)),
          ),
        ),
      );
    } else {
      tables.add(
        AolanFormTable(
          headers: const [],
          rows: List.unmodifiable(
            rows.map((row) => List<String>.unmodifiable(row)),
          ),
        ),
      );
    }
    if (tables.length >= 8) break;
  }
  return tables;
}
