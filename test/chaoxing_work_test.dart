import 'package:flutter_test/flutter_test.dart';

import 'package:xingli/core/schedule/external_calendar_todos.dart';
import 'package:xingli/mini_apps/chaoxing_work/chaoxing_work_models.dart';
import 'package:xingli/mini_apps/chaoxing_work/chaoxing_work_parser.dart';

void main() {
  group('学习通作业状态与时间解析', () {
    test('完成状态与截止文案判定', () {
      expect(isChaoxingCompletedStatus('已完成'), isTrue);
      expect(isChaoxingCompletedStatus('已提交'), isTrue);
      expect(isChaoxingCompletedStatus('待批阅'), isTrue);
      expect(isChaoxingCompletedStatus('已评分'), isTrue);
      expect(isChaoxingCompletedStatus('未提交'), isFalse);
      expect(isChaoxingCompletedStatus('已截止'), isFalse);
      expect(isChaoxingClosedText('剩余时间：已截止'), isTrue);
      expect(isChaoxingClosedText('逾期未交'), isTrue);
      expect(isChaoxingClosedText('剩余 2 天'), isFalse);
    });

    test('按北京时间解析绝对时间与相对剩余时间', () {
      final now = DateTime.utc(2026, 12, 18, 0);
      final parsed = parseChaoxingBeijingTime('2026-12-31 23:59', nowUtc: now);
      expect(parsed, DateTime.utc(2026, 12, 31, 15, 59));
      expect(formatChaoxingBeijingTime(parsed!), '2026-12-31 23:59');

      final remaining = parseChaoxingRemaining('剩余2天3小时5分钟');
      expect(remaining, const Duration(days: 2, hours: 3, minutes: 5));
      expect(
        chaoxingRelativeDeadlineLabel(
          now.add(const Duration(days: 2, hours: 3)),
          now,
        ),
        '剩余 2 天 3 小时',
      );
      expect(chaoxingRelativeDeadlineLabel(now, now), '已截止');
    });

    test('无年份时间按最近年份推断', () {
      final now = DateTime.utc(2026, 12, 18, 0);
      final due = parseChaoxingBeijingTime('01-05 23:59', nowUtc: now);
      expect(due, DateTime.utc(2027, 1, 5, 15, 59));
    });
  });

  group('学习通作业列表解析', () {
    test('解析 li[data] 条目并区分已完成与已截止', () {
      const html = '''
<ul class="work-list">
  <li data="https://mooc1.chaoxing.com/mooc-ans/mooc2/work/task?courseId=11&amp;classId=22&amp;workId=33" aria-label="作业名称：示例作业一 作业状态：未提交 所属课程：《示例课程》 剩余时间：2天3小时5分钟">
    <p class="overHidden2">示例作业一</p>
    <p class="status">未提交</p>
    <div class="time">剩余 2 天 3 小时 5 分钟</div>
  </li>
  <li data="https://mooc1.chaoxing.com/mooc-ans/mooc2/work/task?courseId=11&amp;classId=22&amp;workId=44">
    <p class="overHidden2">示例作业二</p>
    <p class="status">已完成</p>
  </li>
  <li data="https://mooc1.chaoxing.com/mooc-ans/mooc2/work/task?courseId=11&amp;classId=22&amp;workId=55">
    <p class="overHidden2">示例作业三</p>
    <p class="status">已截止</p>
  </li>
</ul>
''';
      final now = DateTime.utc(2026, 12, 18, 0);
      final result = parseChaoxingWorkList(
        html,
        pageUrl: Uri.parse('https://mooc1-api.chaoxing.com/work/stu-work'),
        nowUtc: now,
      );
      expect(result.recognized, isTrue);
      expect(result.items, hasLength(3));
      final first = result.items[0];
      expect(first.title, '示例作业一');
      expect(first.course, '示例课程');
      expect(first.completed, isFalse);
      expect(first.closed, isFalse);
      expect(first.remaining, const Duration(days: 2, hours: 3, minutes: 5));
      expect(first.displayDueAt, now.add(first.remaining!));
      expect(first.detailUrl?.scheme, 'https');
      expect(first.detailUrl?.queryParameters['workId'], '33');
      expect(result.items[1].completed, isTrue);
      expect(result.items[2].closed, isTrue);
      expect(
        sortChaoxingWorks(
          result.items.where((item) => !item.completed).toList(),
          nowUtc: now,
        ).map((item) => item.title),
        ['示例作业一', '示例作业三'],
      );
    });

    test('详情页解析标题、状态、作答时间、满分与说明', () {
      const html = '''
<html>
<head><title>示例作业一 - 学习通</title></head>
<body>
  <h2 class="mark_title">示例作业一</h2>
  <div>《示例课程》 作业状态：未提交</div>
  <div>作答时间：2026-12-20 08:00 至 01-05 23:59</div>
  <div>满分：100分</div>
  <p>请完成第一章习题。</p>
</body>
</html>
''';
      final now = DateTime.utc(2026, 12, 18, 0);
      final detail = parseChaoxingWorkDetail(
        html,
        pageUrl: Uri.parse(
          'https://mooc1.chaoxing.com/mooc-ans/mooc2/work/task?workId=33',
        ),
        nowUtc: now,
      );
      expect(detail.title, '示例作业一');
      expect(detail.course, '示例课程');
      expect(detail.status, '未提交');
      expect(detail.startsAt, DateTime.utc(2026, 12, 20, 0));
      expect(detail.dueAt, DateTime.utc(2027, 1, 5, 15, 59));
      expect(detail.yearInferred, isTrue);
      expect(detail.fullScore, 100);
      expect(detail.summary, contains('请完成第一章习题'));
    });

    test('详情年份推断过期时按列表剩余时间顺延一年', () {
      final now = DateTime.utc(2027, 1, 10, 0);
      const detail = ChaoxingWorkDetail(
        title: '示例作业',
        course: '示例课程',
        status: '未提交',
        dueAt: null,
        yearInferred: true,
      );
      final parsed = parseChaoxingBeijingTime('12-25 12:00', nowUtc: now);
      expect(parsed, DateTime.utc(2026, 12, 25, 4));
      final adjusted = adjustChaoxingDetailYear(
        detail.copyWith(dueAt: parsed),
        nowUtc: now,
        listEstimatedDueAt: now.add(const Duration(days: 20)),
      );
      expect(adjusted.dueAt, DateTime.utc(2027, 12, 25, 4));
    });

    test('识别风控、登录与访问受限页', () {
      expect(
        classifyChaoxingPage(
          '<title>用户登录</title><form id="loginBtn"></form>',
          'https://passport2.chaoxing.com/login',
        ),
        ChaoxingPageKind.login,
      );
      expect(
        classifyChaoxingPage(
          '<script src="https://antispiderShowVerify.ac/verify"></script>',
        ),
        ChaoxingPageKind.riskControl,
      );
      expect(
        classifyChaoxingPage('<div>没有此页面访问权限</div>'),
        ChaoxingPageKind.blocked,
      );
      expect(
        classifyChaoxingPage('<ul><li>示例</li></ul>'),
        ChaoxingPageKind.normal,
      );
      expect(
        classifyChaoxingPage(
          '<h2 class="mark_title">示例作业</h2><p>如无权限请联系任课教师</p>',
        ),
        ChaoxingPageKind.normal,
      );
    });

    test('详情解析兼容无冒号时间、点分隔日期并合并 iframe 详情', () {
      const shell = '''
<html><body>
  <h2 class="mark_title">示例作业一</h2>
  <div>《示例课程》</div>
  <iframe src="https://mooc2-ans.chaoxing.com/mooc2/work/task?workId=33"></iframe>
</body></html>
''';
      const frame = '''
<html><body>
  <div>作业状态：未提交</div>
  <div>截止时间 2026.12.31 23:59</div>
  <div>满分：50分</div>
  <p>请在截止前完成习题。</p>
</body></html>
''';
      final now = DateTime.utc(2026, 12, 18, 0);
      final pageUrl = Uri.parse(
        'https://mooc1.chaoxing.com/mooc-ans/mooc2/work/task?workId=33',
      );
      final candidates = chaoxingDetailFrameCandidates(pageUrl, const [
        'https://mooc2-ans.chaoxing.com/mooc2/work/task?workId=33',
        'https://example.com/ad',
      ]);
      expect(candidates, hasLength(1));
      expect(candidates.single.host, 'mooc2-ans.chaoxing.com');

      final base = parseChaoxingWorkDetail(
        shell,
        pageUrl: pageUrl,
        nowUtc: now,
        fallbackTitle: '示例作业一',
        fallbackCourse: '示例课程',
      );
      final inner = parseChaoxingWorkDetail(
        frame,
        pageUrl: candidates.single,
        nowUtc: now,
        fallbackTitle: base.title,
        fallbackCourse: base.course,
      );
      final merged = mergeChaoxingWorkDetails(base, inner);
      expect(base.dueAt, isNull);
      expect(merged.title, '示例作业一');
      expect(merged.course, '示例课程');
      expect(merged.status, '未提交');
      expect(merged.dueAt, DateTime.utc(2026, 12, 31, 15, 59));
      expect(merged.fullScore, 50);
      expect(merged.summary, contains('请在截止前完成习题'));
      expect(chaoxingDetailHasContent(merged, fallbackTitle: '示例作业一'), isTrue);
      expect(
        chaoxingDetailHasContent(
          base,
          fallbackTitle: '示例作业一',
          fallbackCourse: '示例课程',
        ),
        isFalse,
      );
    });

    test('详情页混入作业列表、隐藏节点和其他作业名称时只保留当前详情', () {
      const html = '''
<html>
<head><title>作业列表 - 学习通</title><style>.x { display: none; }</style></head>
<body>
  <h2>作业列表</h2>
  <ul class="work-list">
    <li data="https://mooc1.chaoxing.com/mooc-ans/mooc2/work/task?workId=11" aria-label="作业名称：其他作业甲 作业状态：未提交 所属课程：《其他课程》 剩余时间：2天">
      <p class="overHidden2">其他作业甲</p>
      <p class="status">未提交</p>
      <div class="time">剩余 2 天</div>
    </li>
    <li data="https://mooc1.chaoxing.com/mooc-ans/mooc2/work/task?workId=12">
      <p class="overHidden2">其他作业乙</p>
      <p class="status">已完成</p>
    </li>
  </ul>
  <div style="display: none;">隐藏作业名称</div>
  <div aria-hidden="true">隐藏作业三</div>
  <h2 class="mark_title">示例作业一</h2>
  <div>《示例课程》 作业状态：未提交</div>
  <div>作答时间：2026-12-20 08:00 至 01-05 23:59</div>
  <div>满分：100分</div>
  <p>请完成第一章习题。</p>
  <div class="questionLi">
    <h3 class="mark_name">1. (单选题)<span class="qtContent">示例题目内容</span></h3>
    <ul class="mark_letter">
      <li class="workTextWrap" data="A">选项 A</li>
      <li class="workTextWrap" data="B">选项 B</li>
    </ul>
  </div>
</body>
</html>
''';
      final detail = parseChaoxingWorkDetail(
        html,
        pageUrl: Uri.parse(
          'https://mooc1.chaoxing.com/mooc-ans/mooc2/work/task?workId=33',
        ),
        nowUtc: DateTime.utc(2026, 12, 18, 0),
        fallbackTitle: '备用标题',
      );
      expect(detail.title, '示例作业一');
      expect(detail.course, '示例课程');
      expect(detail.status, '未提交');
      expect(detail.summary, contains('请完成第一章习题'));
      expect(detail.summary, contains('示例题目内容'));
      expect(detail.summary, contains('选项 A'));
      expect(detail.summary, contains('选项 B'));
      for (final polluted in ['其他作业甲', '其他作业乙', '隐藏作业名称', '隐藏作业三', '作业列表']) {
        expect(detail.summary, isNot(contains(polluted)));
      }
    });

    test('合并 iframe 详情时优先采用内页说明而不是壳页长文本', () {
      final base = ChaoxingWorkDetail(
        title: '示例作业一',
        course: '示例课程',
        status: '',
        summary: List.generate(20, (index) => '壳页其他作业$index').join('\n'),
      );
      const extra = ChaoxingWorkDetail(
        title: '示例作业一',
        course: '示例课程',
        status: '未提交',
        summary: '请在截止前完成习题。',
      );
      final merged = mergeChaoxingWorkDetails(base, extra);
      expect(merged.summary, '请在截止前完成习题。');
      expect(merged.status, '未提交');
    });

    test('日历待办快照可恢复本地作业详情，缺少快照时回退重新获取', () {
      final now = DateTime.utc(2026, 12, 18, 0);
      final detail = ChaoxingWorkDetail(
        title: '示例作业一',
        course: '示例课程',
        status: '未提交',
        startsAt: DateTime.utc(2026, 12, 20, 0),
        dueAt: DateTime.utc(2027, 1, 5, 15, 59),
        yearInferred: true,
        summary: '请完成第一章习题。',
        fullScore: 100,
      );
      final item = ChaoxingWorkItem(
        id: 'work:1:2',
        title: '示例作业一',
        course: '示例课程',
        status: '未提交',
        completed: false,
        detailUrl: Uri.parse('https://mooc1.chaoxing.com/work/task?id=2'),
        remaining: const Duration(hours: 20),
        fetchedAt: now,
      ).withDetail(detail);
      final entries = buildChaoxingCalendarTodos([item]);
      expect(entries, hasLength(1));
      expect(entries.single.payload['hasDetail'], isTrue);

      final restored = restoreChaoxingWorkItem(
        CalendarExternalTodoAction(
          source: chaoxingCalendarTodoSource,
          externalId: entries.single.externalId,
          title: entries.single.title,
          note: entries.single.note,
          payload: entries.single.payload,
        ),
      );
      expect(restored, isNotNull);
      expect(restored!.displayTitle, '示例作业一');
      expect(restored.displayCourse, '示例课程');
      expect(restored.summary, '请完成第一章习题。');
      expect(restored.displayDueAt, DateTime.utc(2027, 1, 5, 15, 59));
      expect(restored.fullScore, 100);
      expect(restored.detail?.yearInferred, isTrue);

      final withoutDetail = ChaoxingWorkItem(
        id: 'work:1:9',
        title: '无详情作业',
        course: '示例课程',
        status: '未提交',
        completed: false,
        detailUrl: null,
        remaining: const Duration(days: 1),
        fetchedAt: now,
      );
      final fallbackEntries = buildChaoxingCalendarTodos([withoutDetail]);
      expect(
        restoreChaoxingWorkItem(
          CalendarExternalTodoAction(
            source: chaoxingCalendarTodoSource,
            externalId: fallbackEntries.single.externalId,
            title: fallbackEntries.single.title,
            payload: fallbackEntries.single.payload,
          ),
        ),
        isNull,
      );
    });

    test('未完成作业映射为北京时间自然日的日历待办', () {
      final now = DateTime.utc(2026, 12, 18, 0);
      final items = [
        ChaoxingWorkItem(
          id: 'work:1:2',
          title: '示例作业一',
          course: '示例课程',
          status: '未提交',
          completed: false,
          detailUrl: Uri.parse('https://mooc1.chaoxing.com/work/task?id=2'),
          remaining: const Duration(hours: 20),
          fetchedAt: now,
        ),
        ChaoxingWorkItem(
          id: 'work:1:3',
          title: '已完成作业',
          course: '示例课程',
          status: '已完成',
          completed: true,
          detailUrl: null,
          remaining: const Duration(days: 1),
          fetchedAt: now,
        ),
        ChaoxingWorkItem(
          id: 'work:1:4',
          title: '无截止时间作业',
          course: '示例课程',
          status: '未提交',
          completed: false,
          detailUrl: null,
        ),
      ];
      final entries = buildChaoxingCalendarTodos(items);
      expect(entries, hasLength(1));
      expect(entries.single.externalId, 'work:1:2');
      expect(entries.single.title, '示例作业一');
      // UTC 2026-12-18 20:00 对应北京时间 2026-12-19 04:00。
      expect(entries.single.dueDate, DateTime(2026, 12, 19));
      expect(entries.single.note, contains('学习通'));
      expect(entries.single.note, contains('示例课程'));
      expect(entries.single.note, contains('04:00 截止'));
    });
  });
}
