import '../../core/schedule/external_calendar_todos.dart';
import 'chaoxing_work_models.dart';

/// 学习通登录入口。
final Uri chaoxingLoginUri = Uri.parse(
  'https://passport2.chaoxing.com/login?fid=&refer=https%3A%2F%2Fi.chaoxing.com',
);

/// 学习通个人空间；未登录时会跳转到登录页，用于确认会话。
final Uri chaoxingHomeUri = Uri.parse('https://i.chaoxing.com/base');

/// 学习通未完成作业聚合页。
final Uri chaoxingWorkListUri = Uri.parse(
  'https://mooc1-api.chaoxing.com/work/stu-work',
);

/// 学习通页面分类结果。
enum ChaoxingPageKind { normal, login, riskControl, blocked }

/// 是否属于学习通域（`chaoxing.com` 或其子域）。
bool isChaoxingHost(String host) {
  final value = host.toLowerCase();
  return value == 'chaoxing.com' || value.endsWith('.chaoxing.com');
}

/// 是否为允许在学习通内部读取作业的地址：仅 HTTPS、学习通域、无用户信息。
bool isAllowedChaoxingUrl(Uri uri) {
  if (uri.scheme != 'https') return false;
  if (uri.userInfo.isNotEmpty) return false;
  return isChaoxingHost(uri.host);
}

/// 判断当前页面是否仍停留在学习通登录页。
bool looksLikeChaoxingLoginPage(String html, [String? pageUrl]) {
  final url = pageUrl ?? '';
  if (RegExp(
    r'passport2\.chaoxing\.com/login|/fanyalogin',
    caseSensitive: false,
  ).hasMatch(url)) {
    return true;
  }
  return RegExp(
        r'''<title>\s*用户登录\s*</title>''',
        caseSensitive: false,
      ).hasMatch(html) ||
      RegExp(
        r'''id=["']loginBtn["']''',
        caseSensitive: false,
      ).hasMatch(_stripScriptsAndStyles(html));
}

/// 是否返回了平台风控/安全验证页。
bool looksLikeChaoxingRiskControlPage(String html) => RegExp(
  r'antispiderShowVerify\.ac|processVerifyPng\.ac',
  caseSensitive: false,
).hasMatch(html);

/// 页面是否已有作业详情页的可见主体结构（用于避免把详情里的提示文案误判为无权限）。
bool _looksLikeChaoxingWorkDetailPage(String html) => RegExp(
  r'''\bmark_title\b|作业详情|作答时间|作答题时间|提交截止时间|作业截止时间''',
  caseSensitive: false,
).hasMatch(_stripScriptsAndStyles(html));

/// 是否返回了无权限/访问受限页。
bool looksLikeChaoxingBlockedPage(String html) {
  if (_looksLikeChaoxingWorkDetailPage(html)) return false;
  return RegExp(r'无权限|没有此页面访问权限|enc校验失败|权限不足|访问受限')
      .hasMatch(_collapseWhitespace(_stripTagsForCheck(html)));
}

/// 综合判断抓取到的页面状态。
ChaoxingPageKind classifyChaoxingPage(String html, [String? pageUrl]) {
  if (looksLikeChaoxingLoginPage(html, pageUrl)) {
    return ChaoxingPageKind.login;
  }
  if (looksLikeChaoxingRiskControlPage(html)) {
    return ChaoxingPageKind.riskControl;
  }
  if (looksLikeChaoxingBlockedPage(html)) {
    return ChaoxingPageKind.blocked;
  }
  return ChaoxingPageKind.normal;
}

/// 解析学习通相对/绝对时间文本为 UTC 时间。
///
/// 学习通所有时间均按北京时间（UTC+8）解析，不依赖系统时区。
DateTime? parseChaoxingBeijingTime(String text, {required DateTime nowUtc}) {
  final value = text.trim();
  if (value.isEmpty) return null;
  final full = RegExp(
    r'(\d{4})\s*[-\/年.]\s*(\d{1,2})\s*[-\/月.]\s*(\d{1,2})\s*[日号]?\s*(\d{1,2})\s*[:：]\s*(\d{2})',
  ).firstMatch(value);
  if (full != null) {
    return _beijingUtc(
      int.parse(full[1]!),
      int.parse(full[2]!),
      int.parse(full[3]!),
      int.parse(full[4]!),
      int.parse(full[5]!),
    );
  }
  final short = RegExp(
    r'(\d{1,2})\s*[-\/月.]\s*(\d{1,2})\s*[日号]?\s*(\d{1,2})\s*[:：]\s*(\d{2})',
  ).firstMatch(value);
  if (short == null) return null;
  final month = int.parse(short[1]!);
  final day = int.parse(short[2]!);
  final hour = int.parse(short[3]!);
  final minute = int.parse(short[4]!);
  return _inferBeijingYear(month, day, hour, minute, nowUtc);
}

/// 解析相对剩余时间，如「剩余2天3小时」「5分钟」。
Duration? parseChaoxingRemaining(String text) {
  final value = text.trim();
  if (value.isEmpty) return null;
  final days = RegExp(r'(\d+)\s*天').firstMatch(value);
  final hours = RegExp(r'(\d+)\s*(?:小时|时)').firstMatch(value);
  final minutes = RegExp(r'(\d+)\s*分').firstMatch(value);
  final seconds = RegExp(r'(\d+)\s*秒').firstMatch(value);
  if (days == null && hours == null && minutes == null && seconds == null) {
    return null;
  }
  return Duration(
    days: days == null ? 0 : int.parse(days[1]!),
    hours: hours == null ? 0 : int.parse(hours[1]!),
    minutes: minutes == null ? 0 : int.parse(minutes[1]!),
    seconds: seconds == null ? 0 : int.parse(seconds[1]!),
  );
}

/// 将 UTC 时间格式化为北京时间 `yyyy-MM-dd HH:mm`。
String formatChaoxingBeijingTime(DateTime utc) {
  final beijing = utc.toUtc().add(const Duration(hours: 8));
  String two(int value) => value.toString().padLeft(2, '0');
  return '${beijing.year}-${two(beijing.month)}-${two(beijing.day)} '
      '${two(beijing.hour)}:${two(beijing.minute)}';
}

/// 以北京时间展示剩余时间；已到期返回「已截止」。
String chaoxingRelativeDeadlineLabel(DateTime dueUtc, DateTime nowUtc) {
  final diff = dueUtc.difference(nowUtc);
  if (diff <= Duration.zero) return '已截止';
  if (diff.inDays >= 1) {
    return '剩余 ${diff.inDays} 天 ${diff.inHours % 24} 小时';
  }
  if (diff.inHours >= 1) {
    return '剩余 ${diff.inHours} 小时 ${diff.inMinutes % 60} 分钟';
  }
  if (diff.inMinutes >= 1) return '剩余 ${diff.inMinutes} 分钟';
  return '即将截止';
}

/// 解析 `work/stu-work` 聚合页的 HTML 列表。
ChaoxingWorkListResult parseChaoxingWorkList(
  String html, {
  required Uri pageUrl,
  required DateTime nowUtc,
}) {
  final items = <ChaoxingWorkItem>[];
  final seenIds = <String>{};
  final rowPattern = RegExp(
    r'''<li([^>]*\bdata=["']([^"']+)["'][^>]*)>([\s\S]{0,8000}?)</li>''',
    caseSensitive: false,
  );
  var rowCount = 0;
  for (final match in rowPattern.allMatches(html)) {
    rowCount += 1;
    final openingTag = match[1]!;
    final body = match[3]!;
    final dataUrl = _decodeHtml(match[2]!);
    final ariaMatch =
        RegExp(
          r'''aria-label=["']([^"']*)["']''',
          caseSensitive: false,
        ).firstMatch(openingTag) ??
        RegExp(
          r'''aria-label=["']([^"']*)["']''',
          caseSensitive: false,
        ).firstMatch(body);
    final aria = ariaMatch == null ? '' : _decodeHtml(ariaMatch[1]!);

    var title = '';
    final titleAria = RegExp(r'作业名称[：:]?\s*([\s\S]*?)作业状态').firstMatch(aria);
    if (titleAria != null) title = _collapseWhitespace(titleAria[1]!);
    if (title.isEmpty) {
      final titleHtml = RegExp(
        r'''<p[^>]*class=["'][^"']*\boverHidden2\b[^"']*["'][^>]*>([\s\S]*?)</p>''',
        caseSensitive: false,
      ).firstMatch(body);
      if (titleHtml != null) {
        title = _collapseWhitespace(_stripHtmlText(titleHtml[1]!));
      }
    }
    if (title.isEmpty) continue;

    var status = '';
    final statusAria = RegExp(r'作业状态[：:]?\s*([\s\S]*?)(?=所属课程|剩余时间|[;；]|$)')
        .firstMatch(aria);
    if (statusAria != null) status = _collapseWhitespace(statusAria[1]!);
    if (status.isEmpty) {
      final statusHtml = RegExp(
        r'''<p[^>]*class=["'][^"']*\bstatus\b[^"']*["'][^>]*>([\s\S]*?)</p>''',
        caseSensitive: false,
      ).firstMatch(body);
      if (statusHtml != null) {
        status = _collapseWhitespace(_stripHtmlText(statusHtml[1]!));
      }
    }

    var course = '';
    final courseAria = RegExp(
      r'所属课程[：:]?\s*《?([^》]*?)》?(?=\s*(?:[;；]|剩余时间|截止|$))',
    ).firstMatch(aria);
    if (courseAria != null) course = _collapseWhitespace(courseAria[1]!);
    if (course.isEmpty) {
      final courseHtml = RegExp('《([^》]{1,120})》').firstMatch(body);
      if (courseHtml != null) {
        course = _collapseWhitespace(_decodeHtml(courseHtml[1]!));
      }
    }

    var remainingText = '';
    final remainingAria = RegExp(r'''剩余时间[：:]?\s*([^;；"'<]*)''')
        .firstMatch(aria);
    if (remainingAria != null) {
      remainingText = _collapseWhitespace(remainingAria[1]!);
    }
    if (remainingText.isEmpty) {
      final remainingHtml = RegExp(
        r'''<div[^>]*class=["'][^"']*\btime\b[^"']*["'][^>]*>([\s\S]*?)</div>''',
        caseSensitive: false,
      ).firstMatch(body);
      if (remainingHtml != null) {
        remainingText = _collapseWhitespace(_stripHtmlText(remainingHtml[1]!));
      }
    }
    final bodyText = _collapseWhitespace(_stripHtmlText(body));
    if (remainingText.isEmpty) {
      final left = RegExp(r'剩余[^\s<]{0,24}').firstMatch(bodyText);
      if (left != null) remainingText = left[0]!;
    }
    final remaining = parseChaoxingRemaining(remainingText);
    var closed =
        isChaoxingClosedText(status) ||
        isChaoxingClosedText(remainingText) ||
        (!isChaoxingCompletedStatus(status) &&
            remaining == null &&
            RegExp(
              r'''<img[^>]*\bsrc=["']?[^"'\s>]*-gray\.[a-z]+''',
              caseSensitive: false,
            ).hasMatch(body));
    final completed = isChaoxingCompletedStatus(status);

    final rawHref = _resolveChaoxingHref(pageUrl, _decodeHref(dataUrl));
    final href = rawHref?.toString();
    final courseId = _queryParam(rawHref, const ['courseId', 'courseid']) ?? '';
    final workId =
        _queryParam(rawHref, const ['workId', 'workid', 'taskrefId', 'id']) ??
        '';
    final id = workId.isNotEmpty
        ? 'work:${courseId.isEmpty ? '0' : courseId}:$workId'
        : 'work:${_fnv1a('$courseId|$title|$href')}';
    if (!seenIds.add(id)) continue;

    items.add(
      ChaoxingWorkItem(
        id: id,
        title: title,
        course: course,
        status: status,
        completed: completed,
        detailUrl: rawHref,
        remaining: remaining,
        fetchedAt: nowUtc.toUtc(),
        closed: closed,
      ),
    );
  }

  final recognized =
      rowCount > 0 ||
      RegExp(r'stu-work|work-list|作业列表|暂无作业|没有作业|未完成|已完成|我的作业').hasMatch(html);
  return ChaoxingWorkListResult(
    recognized: recognized,
    items: List.unmodifiable(items),
  );
}

/// 解析学习通作业详情页，得到标题、课程、状态、作答时间、截止时间与说明。
ChaoxingWorkDetail parseChaoxingWorkDetail(
  String html, {
  required Uri pageUrl,
  required DateTime nowUtc,
  String fallbackTitle = '',
  String fallbackCourse = '',
}) {
  final rawTitleMatch = RegExp(
    r'<title[^>]*>([\s\S]*?)</title>',
    caseSensitive: false,
  ).firstMatch(html);
  final rawTitle = rawTitleMatch == null
      ? ''
      : _collapseWhitespace(_stripHtmlText(rawTitleMatch[1]!))
            .replaceFirst(RegExp(r'\s*[-_]\s*学习通\s*$'), '')
            .trim();
  final headings = <String>[];
  for (final match in RegExp(
    r'''<h[1-6][^>]*class=["'][^"']*\bmark_title\b[^"']*["'][^>]*>([\s\S]*?)</h[1-6]>''',
    caseSensitive: false,
  ).allMatches(html)) {
    final value = _collapseWhitespace(_stripHtmlText(match[1]!));
    if (_isGenericDetailTitle(value) || value.length > 200) continue;
    if (!headings.contains(value)) headings.add(value);
  }
  final fallback = fallbackTitle.trim();
  var title = '';
  if (fallback.isNotEmpty && headings.contains(fallback)) {
    title = fallback;
  } else if (headings.isNotEmpty) {
    title = headings.first;
  } else if (!_isGenericDetailTitle(rawTitle) && rawTitle.length <= 200) {
    title = rawTitle;
  } else if (fallback.isNotEmpty) {
    title = fallback;
  } else {
    final fallbackHeading = RegExp(
      r'<h[12][^>]*>([\s\S]*?)</h[12]>',
      caseSensitive: false,
    ).firstMatch(html);
    final fallbackText = fallbackHeading == null
        ? ''
        : _collapseWhitespace(_stripHtmlText(fallbackHeading[1]!));
    if (!_isGenericDetailTitle(fallbackText) && fallbackText.length <= 200) {
      title = fallbackText;
    } else {
      title = '作业详情';
    }
  }

  // 详情页可能同时包含作业列表、导航或隐藏模板；先过滤这些区域再解析元数据，
  // 避免把其它作业的状态、课程或名称当成当前作业的内容。
  final cleanLines = _htmlToLines(html);
  final singleLine = _collapseWhitespace(cleanLines.join(' '));

  final courses = <String>[];
  for (final match in RegExp(r'《([^》]{1,120})》').allMatches(singleLine)) {
    final value = _collapseWhitespace(match[1]!);
    if (value.isNotEmpty && !courses.contains(value)) courses.add(value);
  }
  final courseLabel = RegExp(r'所属课程[：:]?\s*([^\s，,。;；]{1,120})')
      .firstMatch(singleLine);
  if (courseLabel != null) {
    final value = _collapseWhitespace(courseLabel[1]!);
    if (value.isNotEmpty && !courses.contains(value)) courses.add(value);
  }
  final fallbackCourseName = fallbackCourse.trim();
  var course = '';
  if (fallbackCourseName.isNotEmpty) {
    // 列表/外层壳传下来的课程属于当前作业，比页面中任何其它《》文本更可靠。
    course = fallbackCourseName;
  } else if (courses.isNotEmpty) {
    course = courses.first;
  }

  var status = '';
  final statusMatch = RegExp(
    r'(?:作业状态|作答状态|状态)\s*[：:]\s*(未提交|未开始|未完成|进行中|待提交|待完成|已完成|已提交|待批阅|待评分|已批阅|已批复|已批改|已评分|已打分|已交|已过期|已截止)',
  ).firstMatch(singleLine);
  if (statusMatch != null) {
    status = statusMatch[1]!;
  } else if (RegExp(r'已提交|已交').hasMatch(rawTitle) &&
      !RegExp(r'重新提交|修改答案').hasMatch(html)) {
    status = '已提交';
  }

  final dateToken =
      r'((?:\d{4}\s*[-\/年.]\s*)?\d{1,2}\s*[-\/月.]\s*\d{1,2}\s*[日号]?\s*\d{1,2}\s*[:：]\s*\d{2}(?:\s*[:：]\s*\d{2})?)';
  DateTime? startsAt;
  DateTime? dueAt;
  var yearInferred = false;
  final rangeMatch = RegExp(
    '(?:作答时间|作答题时间|作业时间|答题时间|考试时间|开放时间|有效时间|起止时间)\\s*[：:]?\\s*$dateToken\\s*(?:至|~|到|—|–|-)\\s*$dateToken',
  ).firstMatch(singleLine);
  if (rangeMatch != null) {
    final startText = rangeMatch[1]!;
    final endText = rangeMatch[2]!;
    startsAt = parseChaoxingBeijingTime(startText, nowUtc: nowUtc);
    dueAt = parseChaoxingBeijingTime(endText, nowUtc: nowUtc);
    yearInferred = !RegExp(r'\d{4}').hasMatch(endText);
    if (startsAt != null &&
        dueAt != null &&
        !dueAt.isAfter(startsAt) &&
        yearInferred &&
        !RegExp(r'\d{4}').hasMatch(startText)) {
      final shifted = _shiftBeijingYear(dueAt, 1);
      if (shifted != null && shifted.isAfter(startsAt)) dueAt = shifted;
    }
  }
  if (dueAt == null) {
    final singleMatch = RegExp(
      '(?:提交截止时间|截止时间|结束时间|作业截止时间|答题截止时间|最晚提交时间|截止日期|结束日期)\\s*[：:]?\\s*$dateToken',
    ).firstMatch(singleLine);
    if (singleMatch != null) {
      final dueText = singleMatch[1]!;
      dueAt = parseChaoxingBeijingTime(dueText, nowUtc: nowUtc);
      yearInferred = !RegExp(r'\d{4}').hasMatch(dueText);
    }
  }

  double? fullScore;
  final scoreMatch = RegExp(r'满分\s*[：:]?\s*(\d+(?:\.\d+)?)\s*分?')
      .firstMatch(singleLine);
  if (scoreMatch != null) {
    final value = double.tryParse(scoreMatch[1]!);
    if (value != null && value > 0 && value <= 10000) fullScore = value;
  }

  final summary = _buildSummary(
    cleanLines,
    html: html,
    title: title,
    course: course,
  );
  return ChaoxingWorkDetail(
    title: title,
    course: course,
    status: status,
    startsAt: startsAt,
    dueAt: dueAt,
    yearInferred: yearInferred,
    summary: summary,
    fullScore: fullScore,
  );
}

/// 详情页只写了月日时，用列表里的倒计时修正跨年：列表显示仍在校内且详情推断已过期时，年份 +1。
ChaoxingWorkDetail adjustChaoxingDetailYear(
  ChaoxingWorkDetail detail, {
  required DateTime nowUtc,
  DateTime? listEstimatedDueAt,
}) {
  final due = detail.dueAt;
  if (!detail.yearInferred || due == null) return detail;
  if (due.isAfter(nowUtc)) return detail;
  if (listEstimatedDueAt == null || !listEstimatedDueAt.isAfter(nowUtc)) {
    return detail;
  }
  final shiftedDue = _shiftBeijingYear(due, 1);
  if (shiftedDue == null || !shiftedDue.isAfter(nowUtc)) return detail;
  final shiftedStart = detail.startsAt == null
      ? null
      : _shiftBeijingYear(detail.startsAt!, 1);
  return ChaoxingWorkDetail(
    title: detail.title,
    course: detail.course,
    status: detail.status,
    startsAt: shiftedStart ?? detail.startsAt,
    dueAt: shiftedDue,
    yearInferred: true,
    summary: detail.summary,
    fullScore: detail.fullScore,
  );
}

/// 合并外层页面与 iframe 内页解析出的详情：优先采用提供截止时间的来源，
/// 其余字段用另一个来源补齐。
ChaoxingWorkDetail mergeChaoxingWorkDetails(
  ChaoxingWorkDetail base,
  ChaoxingWorkDetail extra,
) {
  final useExtraDue = extra.dueAt != null && base.dueAt == null;
  final extraTitle = extra.title.trim();
  final extraCourse = extra.course.trim();
  final extraSummary = extra.summary.trim();
  final baseSummary = base.summary.trim();
  final extraStatus = extra.status.trim();
  final dueAt = base.dueAt ?? extra.dueAt;
  final startsAt = base.startsAt ?? extra.startsAt;
  final baseTitle = base.title.trim();
  final title = !_isGenericDetailTitle(baseTitle)
      ? base.title
      : extraTitle.isNotEmpty
      ? extra.title
      : base.title;
  final course = extraCourse.isNotEmpty ? extra.course : base.course;
  // iframe 内页通常才是真正的作业详情；外层壳页面即使文本更长也多是导航或列表。
  final summary = extraSummary.isNotEmpty ? extraSummary : baseSummary;
  return ChaoxingWorkDetail(
    title: title,
    course: course,
    status: extraStatus.isNotEmpty ? extraStatus : base.status,
    startsAt: startsAt,
    dueAt: dueAt,
    yearInferred: useExtraDue ? extra.yearInferred : base.yearInferred,
    summary: summary,
    fullScore: base.fullScore ?? extra.fullScore,
  );
}

/// 详情是否已经解析到截止时间、状态或有效说明；只有外层壳页面时返回 `false`。
bool chaoxingDetailHasContent(
  ChaoxingWorkDetail detail, {
  String fallbackTitle = '',
  String fallbackCourse = '',
}) {
  if (detail.dueAt != null ||
      detail.startsAt != null ||
      detail.status.trim().isNotEmpty ||
      detail.fullScore != null) {
    return true;
  }
  final summary = detail.summary.trim();
  if (summary.isEmpty) return false;
  return summary != detail.title.trim() &&
      summary != detail.course.trim() &&
      summary != fallbackTitle.trim() &&
      summary != fallbackCourse.trim();
}

/// 从详情页的可访问子框架中提取可继续读取的学习通 iframe 地址。
///
/// 部分学习通详情页只在跨域 iframe 内渲染作业信息，外层壳页面无法通过脚本
/// 读取子文档；这里筛选出与作业相关的学习通域名地址，交给上层直接导航读取。
List<Uri> chaoxingDetailFrameCandidates(
  Uri pageUrl,
  Iterable<String> frameUrls,
) {
  final result = <Uri>[];
  final seen = <String>{_normalizeUriKey(pageUrl)};
  for (final raw in frameUrls) {
    final uri = _resolveChaoxingHref(pageUrl, raw);
    if (uri == null) continue;
    if (!seen.add(_normalizeUriKey(uri))) continue;
    final path = uri.path.toLowerCase();
    final host = uri.host.toLowerCase();
    final relevant =
        path.contains('work') ||
        path.contains('task') ||
        path.contains('mooc') ||
        host.contains('mooc');
    if (!relevant) continue;
    result.add(uri);
  }
  return result;
}

String _normalizeUriKey(Uri uri) {
  final value = uri.toString();
  return value.endsWith('/') ? value.substring(0, value.length - 1) : value;
}

/// 按截止时间排序未完成作业：未截止的在前并按截止时间升序，其余在后。
List<ChaoxingWorkItem> sortChaoxingWorks(
  List<ChaoxingWorkItem> items, {
  required DateTime nowUtc,
}) {
  final sorted = List<ChaoxingWorkItem>.of(items);
  sorted.sort((a, b) {
    final aOver = a.isOverdueAt(nowUtc);
    final bOver = b.isOverdueAt(nowUtc);
    if (aOver != bOver) return aOver ? 1 : -1;
    final aDue = a.displayDueAt;
    final bDue = b.displayDueAt;
    if (aDue == null && bDue == null) return a.id.compareTo(b.id);
    if (aDue == null) return 1;
    if (bDue == null) return -1;
    final compare = aOver ? bDue.compareTo(aDue) : aDue.compareTo(bDue);
    if (compare != 0) return compare;
    return a.id.compareTo(b.id);
  });
  return sorted;
}

/// 学习通作业同步到日历待办时使用的来源标识。
const String chaoxingCalendarTodoSource = 'chaoxing';

/// 把未完成作业映射为日历待办：只包含仍有截止时间（精确或列表估算）的作业。
///
/// 日历待办按自然日展示，这里统一把 UTC 截止时间换算成北京时间日期与时刻，
/// 避免设备时区不同导致作业落到错误的日期。已完成项由调用方过滤，这里再兜底
/// 跳过一次。
List<CalendarExternalTodo> buildChaoxingCalendarTodos(
  Iterable<ChaoxingWorkItem> items,
) {
  final entries = <CalendarExternalTodo>[];
  final seen = <String>{};
  for (final item in items) {
    if (item.isCompleted || !seen.add(item.id)) continue;
    final due = item.displayDueAt;
    final title = item.displayTitle.trim();
    if (due == null || title.isEmpty) continue;
    final beijing = due.toUtc().add(const Duration(hours: 8));
    final dueDate = DateTime(beijing.year, beijing.month, beijing.day);
    final course = item.displayCourse.trim();
    final clock = formatChaoxingBeijingTime(due).split(' ').last;
    final note = [
      '学习通',
      if (course.isNotEmpty) course,
      '$clock 截止',
    ].join(' · ');
    entries.add(
      CalendarExternalTodo(
        externalId: item.id,
        title: title,
        dueDate: dueDate,
        note: note,
        payload: buildChaoxingCalendarTodoPayload(item),
      ),
    );
  }
  return entries;
}

/// 把作业快照编码成日历待办可保存的字段，供从首页直接打开原生详情页。
Map<String, Object?> buildChaoxingCalendarTodoPayload(ChaoxingWorkItem item) {
  final detail = item.detail;
  final payload = <String, Object?>{
    'hasDetail': detail != null,
    'title': item.displayTitle,
    'course': item.displayCourse,
    'status': item.displayStatus,
    'closed': item.closed,
  };
  if (detail != null) {
    payload['summary'] = item.summary;
    payload['yearInferred'] = detail.yearInferred;
    if (detail.startsAt != null) {
      payload['detailStartsAt'] = detail.startsAt!.toUtc().toIso8601String();
    }
    if (detail.dueAt != null) {
      payload['detailDueAt'] = detail.dueAt!.toUtc().toIso8601String();
    }
    if (detail.fullScore != null) payload['fullScore'] = detail.fullScore;
  }
  if (item.startsAt != null) {
    payload['startsAt'] = item.startsAt!.toUtc().toIso8601String();
  }
  if (item.dueAt != null) {
    payload['dueAt'] = item.dueAt!.toUtc().toIso8601String();
  }
  if (item.fetchedAt != null) {
    payload['fetchedAt'] = item.fetchedAt!.toUtc().toIso8601String();
  }
  if (item.remaining != null) {
    payload['remainingSeconds'] = item.remaining!.inSeconds;
  }
  if (item.detailError != null) payload['detailError'] = item.detailError;
  return payload;
}

/// 从日历待办保存的快照恢复作业条目；没有详情快照时返回 `null`，由调用方
/// 进入学习通页面按 [CalendarExternalTodoAction.externalId] 重新获取。
ChaoxingWorkItem? restoreChaoxingWorkItem(CalendarExternalTodoAction action) {
  final payload = action.payload;
  if (payload['hasDetail'] != true) return null;
  final title = _payloadText(payload, 'title') ?? action.title.trim();
  final course = _payloadText(payload, 'course') ?? '';
  final status = _payloadText(payload, 'status') ?? '';
  final detail = ChaoxingWorkDetail(
    title: title,
    course: course,
    status: status,
    startsAt: _payloadDate(payload, 'detailStartsAt'),
    dueAt: _payloadDate(payload, 'detailDueAt'),
    yearInferred: payload['yearInferred'] == true,
    summary: _payloadText(payload, 'summary') ?? '',
    fullScore: _payloadDouble(payload, 'fullScore'),
  );
  final remainingSeconds = _payloadInt(payload, 'remainingSeconds');
  return ChaoxingWorkItem(
    id: action.externalId,
    title: title,
    course: course,
    status: status,
    completed: false,
    detailUrl: null,
    startsAt: _payloadDate(payload, 'startsAt'),
    dueAt: _payloadDate(payload, 'dueAt'),
    remaining: remainingSeconds == null
        ? null
        : Duration(seconds: remainingSeconds),
    fetchedAt: _payloadDate(payload, 'fetchedAt'),
    closed: payload['closed'] == true,
    detail: detail,
    detailError: _payloadText(payload, 'detailError'),
  );
}

String? _payloadText(Map<String, Object?> payload, String key) {
  final value = payload[key];
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

DateTime? _payloadDate(Map<String, Object?> payload, String key) {
  final raw = _payloadText(payload, key);
  if (raw == null) return null;
  return DateTime.tryParse(raw)?.toUtc();
}

double? _payloadDouble(Map<String, Object?> payload, String key) {
  final value = payload[key];
  return value is num ? value.toDouble() : null;
}

int? _payloadInt(Map<String, Object?> payload, String key) {
  final value = payload[key];
  return value is num ? value.toInt() : null;
}

DateTime? _beijingUtc(int year, int month, int day, int hour, int minute) {
  if (year < 2000 || year > 2100) return null;
  if (month < 1 || month > 12) return null;
  if (day < 1 || day > 31) return null;
  if (hour < 0 || hour > 23) return null;
  if (minute < 0 || minute > 59) return null;
  final check = DateTime.utc(year, month, day, hour, minute);
  if (check.year != year ||
      check.month != month ||
      check.day != day ||
      check.hour != hour ||
      check.minute != minute) {
    return null;
  }
  return check.subtract(const Duration(hours: 8));
}

DateTime? _inferBeijingYear(
  int month,
  int day,
  int hour,
  int minute,
  DateTime nowUtc,
) {
  final beijingNow = nowUtc.toUtc().add(const Duration(hours: 8));
  final year = beijingNow.year;
  DateTime? best;
  var bestDiff = 1 << 62;
  for (var offset = -1; offset <= 1; offset++) {
    final candidate = _beijingUtc(year + offset, month, day, hour, minute);
    if (candidate == null) continue;
    final diff = candidate.difference(nowUtc.toUtc()).inMilliseconds.abs();
    if (diff < bestDiff) {
      bestDiff = diff;
      best = candidate;
    }
  }
  return best;
}

DateTime? _shiftBeijingYear(DateTime utc, int delta) {
  final beijing = utc.toUtc().add(const Duration(hours: 8));
  return _beijingUtc(
    beijing.year + delta,
    beijing.month,
    beijing.day,
    beijing.hour,
    beijing.minute,
  );
}

String _decodeHref(String input) {
  var text = input.trim();
  if (!text.contains('://') &&
      RegExp(r'^https?%3a%2f%2f', caseSensitive: false).hasMatch(text)) {
    try {
      text = Uri.decodeComponent(text).trim();
    } catch (_) {
      // 保留原文，交给 URL 解析与来源校验处理。
    }
  } else if (RegExp(r'^%2f%2f', caseSensitive: false).hasMatch(text)) {
    try {
      text = Uri.decodeComponent(text).trim();
    } catch (_) {
      // 同上。
    }
  }
  return text;
}

Uri? _resolveChaoxingHref(Uri pageUrl, String raw) {
  final value = _decodeHref(raw);
  if (value.isEmpty) return null;
  Uri target;
  try {
    target = pageUrl.resolve(value);
  } catch (_) {
    return null;
  }
  try {
    if (isChaoxingHost(target.host) && target.scheme == 'http') {
      target = target.replace(scheme: 'https');
    }
    if (!isAllowedChaoxingUrl(target)) return null;
  } catch (_) {
    return null;
  }
  return target;
}

String? _queryParam(Uri? uri, List<String> names) {
  if (uri == null) return null;
  final params = uri.queryParameters;
  for (final name in names) {
    final value = params[name];
    if (value != null && value.trim().isNotEmpty) return value.trim();
    for (final entry in params.entries) {
      if (entry.key.toLowerCase() == name.toLowerCase() &&
          entry.value.trim().isNotEmpty) {
        return entry.value.trim();
      }
    }
  }
  return null;
}

String _buildSummary(
  List<String> lines, {
  required String html,
  required String title,
  required String course,
}) {
  final otherTitles = _collectOtherWorkTitles(html, title);
  final result = <String>[];
  final seen = <String>{};
  for (final raw in lines) {
    final line = raw.trim();
    if (line.isEmpty || seen.contains(line)) continue;
    if (line == title || line == course || line == '《$course》') continue;
    if (RegExp(
      r'^(?:作答时间|作答题时间|作业时间|提交截止时间|截止时间|结束时间|作业截止时间|答题截止时间|最晚提交时间|截止日期|结束日期|作业状态|作答状态|状态|满分|题量)\s*[：:]',
    ).hasMatch(line)) {
      continue;
    }
    if (RegExp(
      r'^(?:首页|课程|作业|返回|提交|提交作业|保存|上一页|下一页|登录|学习通|操作|提示|查看模式|作业详情|作业列表|未完成作业|我的作业|课程作业|查看详情|展开|收起|更多|全部|已完成|未完成)$',
    ).hasMatch(line)) {
      continue;
    }
    if (_isForeignWorkLine(line, otherTitles)) continue;
    seen.add(line);
    result.add(line);
    if (result.length >= 60) break;
  }
  var summary = result.join('\n').trim();
  if (summary.length > 900) {
    summary = '${summary.substring(0, 900)}…';
  }
  return summary;
}

bool _isGenericDetailTitle(String value) {
  final normalized = value.replaceAll(RegExp(r'\s+'), '');
  return normalized.isEmpty ||
      normalized == '作业' ||
      normalized == '作业详情' ||
      normalized == '作业详情-学习通' ||
      normalized == '作业列表' ||
      normalized == '未完成作业' ||
      normalized == '我的作业' ||
      normalized == '课程作业' ||
      normalized == '查看详情' ||
      normalized == '学习通';
}

/// 收集页面中其它作业的标题（列表行、aria-label、多个 mark_title 等），用于
/// 从当前作业说明中排除这些名称，避免详情页混入整页作业列表。
List<String> _collectOtherWorkTitles(String html, String currentTitle) {
  final titles = <String>[];
  final seen = <String>{};
  final current = currentTitle.trim();
  void add(String raw) {
    var clean = _collapseWhitespace(_stripHtmlText(raw));
    clean = clean
        .replaceFirst(RegExp(r'^[《\s]+'), '')
        .replaceFirst(RegExp(r'[》\s]+$'), '')
        .trim();
    if (clean.isEmpty || clean.length > 120 || clean == current) return;
    if (seen.add(clean)) titles.add(clean);
  }

  for (final match in RegExp(
    r'''aria-label\s*=\s*(?:"([^"]*)"|'([^']*)')''',
    caseSensitive: false,
  ).allMatches(html)) {
    final aria = _decodeHtml(match[1] ?? match[2] ?? '');
    final titleMatch = RegExp(r'作业名称[：:]?\s*([\s\S]*?)(?=作业状态|[;；]|$)')
        .firstMatch(aria);
    if (titleMatch != null) {
      add(titleMatch[1]!);
      continue;
    }
    if (RegExp(r'作业|未交|待批阅|已完成').hasMatch(aria)) {
      final first = aria.split(RegExp(r'[;；]')).first.trim();
      if (first.isNotEmpty && !RegExp(r'[：:]').hasMatch(first)) add(first);
    }
  }
  for (final match in RegExp(
    r'''class\s*=\s*["'][^"']*\boverHidden2\b[^"']*["'][^>]*>([\s\S]*?)<''',
    caseSensitive: false,
  ).allMatches(html)) {
    add(match[1]!);
  }
  for (final match in RegExp(
    r'''class\s*=\s*["'][^"']*\bmark_title\b[^"']*["'][^>]*>([\s\S]*?)</''',
    caseSensitive: false,
  ).allMatches(html)) {
    add(match[1]!);
  }
  return titles;
}

bool _isForeignWorkLine(String line, List<String> titles) {
  if (titles.isEmpty) return false;
  final metadata = RegExp(
    r'作业状态|所属课程|剩余时间|剩余\s*\d|未提交|已完成|已提交|已截止|待批阅|已批阅|已批改|已过期',
  );
  for (final name in titles) {
    if (name.length < 2) continue;
    if (line == name || line == '《$name》') return true;
    final numbered = RegExp(
      '^\\s*(?:\\d+[.、．)]\\s*)?${RegExp.escape(name)}\\s*\$',
    );
    if (numbered.hasMatch(line)) return true;
    if (line.startsWith(name) && metadata.hasMatch(line)) return true;
    if (line.contains(name) && line.contains('作业状态')) return true;
  }
  return false;
}

bool _isWhitespaceCode(int code) =>
    code == 0x20 ||
    code == 0x09 ||
    code == 0x0a ||
    code == 0x0d ||
    code == 0xa0 ||
    code == 0x3000;

String _collapseWhitespace(String input) {
  final buffer = StringBuffer();
  var pendingSpace = false;
  for (final rune in input.runes) {
    if (_isWhitespaceCode(rune)) {
      if (buffer.isNotEmpty) pendingSpace = true;
      continue;
    }
    if (pendingSpace) {
      buffer.write(' ');
      pendingSpace = false;
    }
    buffer.writeCharCode(rune);
  }
  return buffer.toString().trim();
}

String _decodeHtml(String input) {
  var text = input;
  text = text.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (match) {
    final code = int.tryParse(match[1]!, radix: 16);
    return code == null ? match[0]! : String.fromCharCode(code);
  });
  text = text.replaceAllMapped(RegExp(r'&#(\d+);'), (match) {
    final code = int.tryParse(match[1]!);
    return code == null ? match[0]! : String.fromCharCode(code);
  });
  return text
      .replaceAll(RegExp(r'&nbsp;', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'&lt;', caseSensitive: false), '<')
      .replaceAll(RegExp(r'&gt;', caseSensitive: false), '>')
      .replaceAll(RegExp(r'&quot;', caseSensitive: false), '"')
      .replaceAll(RegExp(r'&apos;', caseSensitive: false), "'")
      .replaceAll(RegExp(r'&ldquo;', caseSensitive: false), '“')
      .replaceAll(RegExp(r'&rdquo;', caseSensitive: false), '”')
      .replaceAll(RegExp(r'&hellip;', caseSensitive: false), '…')
      .replaceAll(RegExp(r'&mdash;', caseSensitive: false), '—')
      .replaceAll(RegExp(r'&amp;', caseSensitive: false), '&');
}

String _stripScriptsAndStyles(String html) => html
    .replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), ' ')
    .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), ' ');

String _stripTagsForCheck(String html) =>
    _stripScriptsAndStyles(html).replaceAll(RegExp(r'<[^>]*>'), ' ');

String _stripHtmlText(String html) => _decodeHtml(
  _stripScriptsAndStyles(html).replaceAll(RegExp(r'<[^>]*>'), ' '),
);

const _htmlSkippedTags = <String>{
  'script',
  'style',
  'noscript',
  'template',
  'head',
  'svg',
  'canvas',
  'iframe',
  'frame',
  'frameset',
  'nav',
  'footer',
  'aside',
  'button',
  'select',
  'textarea',
  'option',
};

const _htmlVoidTags = <String>{
  'area',
  'base',
  'br',
  'col',
  'embed',
  'hr',
  'img',
  'input',
  'link',
  'meta',
  'param',
  'source',
  'track',
  'wbr',
};

const _htmlBlockTags = <String>{
  'address',
  'article',
  'aside',
  'blockquote',
  'br',
  'dd',
  'div',
  'dl',
  'dt',
  'figcaption',
  'figure',
  'footer',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'header',
  'hr',
  'li',
  'main',
  'nav',
  'ol',
  'p',
  'pre',
  'section',
  'table',
  'td',
  'th',
  'tr',
  'ul',
};

class _HtmlTextFrame {
  const _HtmlTextFrame(this.tag, {required this.skip});

  final String tag;
  final bool skip;
}

List<String> _htmlToLines(String html) {
  final source = html
      .replaceAll(RegExp(r'<!--[\s\S]*?-->', caseSensitive: false), ' ')
      .replaceAll(
        RegExp(r'<!\[CDATA\[[\s\S]*?\]\]>', caseSensitive: false),
        ' ',
      )
      .replaceAll(RegExp(r'<![^>]*>'), ' ');
  final buffer = StringBuffer();
  final stack = <_HtmlTextFrame>[];
  bool skipping() => stack.isNotEmpty && stack.last.skip;
  void addBreak() {
    if (buffer.isNotEmpty) buffer.write('\n');
  }

  final token = RegExp(r'<[^>]*>|[^<]+', multiLine: true);
  for (final match in token.allMatches(source)) {
    final value = match[0]!;
    if (!value.startsWith('<')) {
      if (skipping()) continue;
      final decoded = _decodeHtml(value);
      buffer.write(decoded.trim().isEmpty ? ' ' : decoded);
      continue;
    }
    if (value.startsWith('</')) {
      final closeMatch = RegExp(r'^</\s*([a-zA-Z][\w:-]*)\s*>$')
          .firstMatch(value);
      if (closeMatch == null) continue;
      final tag = closeMatch[1]!.toLowerCase();
      if (_htmlBlockTags.contains(tag)) addBreak();
      final index = stack.lastIndexWhere((frame) => frame.tag == tag);
      if (index >= 0) stack.removeRange(index, stack.length);
      continue;
    }
    if (value.startsWith('<!') || value.startsWith('<?')) continue;
    final openMatch = RegExp(r'^<\s*([a-zA-Z][\w:-]*)([\s\S]*?)/?>$')
        .firstMatch(value);
    if (openMatch == null) continue;
    final tag = openMatch[1]!.toLowerCase();
    final attrs = openMatch[2] ?? '';
    final selfClosing = value.endsWith('/>') || _htmlVoidTags.contains(tag);
    final skip = skipping() || _shouldSkipHtmlElement(tag, attrs);
    if (_htmlBlockTags.contains(tag)) addBreak();
    if (!selfClosing) stack.add(_HtmlTextFrame(tag, skip: skip));
    if (selfClosing && (tag == 'br' || tag == 'hr')) addBreak();
  }
  final result = <String>[];
  for (final raw in buffer.toString().split('\n')) {
    final line = _collapseWhitespace(raw);
    if (line.isNotEmpty) result.add(line);
  }
  return result;
}

bool _shouldSkipHtmlElement(String tag, String attrs) {
  if (_htmlSkippedTags.contains(tag)) return true;
  final lower = attrs.toLowerCase();
  if (RegExp(r'(?:^|\s)hidden(?:\s|=|$|/)').hasMatch(lower)) return true;
  if (RegExp(
    r'''aria-hidden\s*=\s*(?:"true"|'true'|true)''',
    caseSensitive: false,
  ).hasMatch(attrs)) {
    return true;
  }
  if (RegExp(
    r'''style\s*=\s*(?:"[^"]*(?:display\s*:\s*none|visibility\s*:\s*hidden)[^"]*"|'[^']*(?:display\s*:\s*none|visibility\s*:\s*hidden)[^']*')''',
    caseSensitive: false,
  ).hasMatch(attrs)) {
    return true;
  }
  final classes =
      '${_extractHtmlAttr(attrs, 'class')} ${_extractHtmlAttr(attrs, 'id')}'
          .trim();
  if (classes.isNotEmpty &&
      RegExp(
        r'overHidden2|work[-_]?list|stu[-_]?work|work[-_]?item|task[-_]?list|task[-_]?item|assignment[-_]?list|homework[-_]?list|(?:^|[\s_-])(?:nav|menu|sidebar|breadcrumb|toolbar|topbar|navbar|footer|header)(?:$|[\s_-])',
        caseSensitive: false,
      ).hasMatch(classes)) {
    return true;
  }
  if (tag == 'li') {
    // 作业列表行通常是带地址的 li[data]；答题选项也可能带短 data（如 A/B），不能误删。
    final data = _extractHtmlAttr(attrs, 'data');
    if (data.isNotEmpty &&
        (data.contains('://') ||
            data.contains('/') ||
            data.toLowerCase().contains('workid'))) {
      return true;
    }
    if (RegExp(
      r'作业名称|作业状态|剩余时间|overHidden2|work[-_]?item',
      caseSensitive: false,
    ).hasMatch(attrs)) {
      return true;
    }
  }
  if (tag == 'a') {
    if (RegExp(
      r'作业名称|作业状态|overHidden2',
      caseSensitive: false,
    ).hasMatch(attrs)) {
      return true;
    }
    final href = _extractHtmlAttr(attrs, 'href');
    final lowerHref = href.toLowerCase();
    if (lowerHref.contains('work/task') ||
        lowerHref.contains('workid=') ||
        RegExp(r'/work(?:/|$)').hasMatch(lowerHref)) {
      return true;
    }
  }
  return false;
}

String _extractHtmlAttr(String attrs, String name) {
  final pattern = RegExp(
    '${RegExp.escape(name)}\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\'|([^\\s>]+))',
    caseSensitive: false,
  );
  final match = pattern.firstMatch(attrs);
  if (match == null) return '';
  return match[1] ?? match[2] ?? match[3] ?? '';
}

int _fnv1a(String input) {
  var hash = 0x811c9dc5;
  for (final unit in input.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash;
}
