import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xingli/core/academic/course_credits.dart';
import 'package:xingli/core/app_manifest.dart';
import 'package:xingli/core/app_registry.dart';
import 'package:xingli/core/auth/campus_transport.dart';
import 'package:xingli/core/auth/service_auth_spec.dart';
import 'package:xingli/core/auth/session_executor.dart';
import 'package:xingli/core/credit_format.dart';
import 'package:xingli/core/logging/diagnostic_error.dart';
import 'package:xingli/mini_apps/academic/academic_controller.dart';
import 'package:xingli/mini_apps/academic/academic_models.dart';
import 'package:xingli/mini_apps/academic/academic_rank_history.dart';
import 'package:xingli/mini_apps/academic_plan/academic_plan_api.dart';
import 'package:xingli/mini_apps/academic_plan/academic_plan_controller.dart';
import 'package:xingli/mini_apps/academic_plan/academic_plan_models.dart';
import 'package:xingli/mini_apps/campus_card/campus_card_api.dart';
import 'package:xingli/mini_apps/campus_card/campus_card_models.dart';
import 'package:xingli/mini_apps/credit_categories/credit_categories_api.dart';
import 'package:xingli/mini_apps/credit_categories/credit_categories_models.dart';
import 'package:xingli/mini_apps/free_classroom/free_classroom_models.dart';
import 'package:xingli/mini_apps/labor_score/labor_score_api.dart';
import 'package:xingli/mini_apps/labor_score/labor_score_models.dart';
import 'package:xingli/mini_apps/registry.dart';
import 'package:xingli/mini_apps/score/score_controller.dart';
import 'package:xingli/mini_apps/score/score_course_credit_source.dart';
import 'package:xingli/mini_apps/score/score_models.dart'
    hide formatCreditValue;

AcademicSummary _parseAcademic(Map<String, dynamic> json) =>
    AcademicSummary.fromJson(json, fetchedAt: DateTime(2025, 9, 1));

Map<String, dynamic> _allAcademic(Object? value) => {
  'XH': '202512340001',
  for (final k in [
    'YXZXF',
    'YHXF',
    'PJJD',
    'GPA',
    'PJF',
    'JQPJF',
    'BJPM',
    'ZYPM',
    'KCTGL',
    'XFJD',
  ])
    k: value,
};

Widget _entry(BuildContext context) => const Scaffold(body: Text('测试详情'));

AppManifest _card(
  String id, {
  int order = 0,
  Future<void> Function()? onRefresh,
  Future<void> Function(bool bound)? onPortalBindingChanged,
}) => AppManifest.cardOnly(
  id: id,
  label: id,
  onPortalBindingChanged: onPortalBindingChanged,
  studyCard: StudyCardContribution(
    builder: (_) => Text(id),
    order: order,
    onRefresh: onRefresh,
  ),
);

void main() {
  group('AcademicSummary', () {
    test('新生空串、全零、null 与缺失字段均安全归零', () {
      final empty = _parseAcademic(_allAcademic(''));
      expect(empty.creditProgressRatio, 0);
      expect(empty.creditProgressText, '0%');
      expect(empty.passRateText, '--');
      expect(empty.gpa, '');

      final zero = _parseAcademic(_allAcademic('0'));
      expect(zero.creditProgressRatio, 0);
      expect(zero.creditProgressText, '0%');
      expect(zero.passRateText, '0%');

      for (final v in [null, 'null', 'NULL']) {
        final s = _parseAcademic(_allAcademic(v));
        expect(s.requiredCredits, '');
        expect(s.creditProgress, '');
        expect(s.creditProgressRatio, 0);
        expect(s.passRateText, '--');
      }

      final missing = _parseAcademic({'XH': '202512340001'});
      expect(missing.creditProgressRatio, 0);
      expect(missing.creditProgressText, '0%');
      expect(missing.passRateText, '--');
    });

    test('XFJD 解析与缺失时按已获/应修推算，creditProgressText 同源', () {
      AcademicSummary of(Map<String, dynamic> json) => _parseAcademic(json);
      expect(
        of({'XH': '202512340001', 'XFJD': '32.9%'}).creditProgressRatio,
        closeTo(0.329, 1e-9),
      );
      expect(
        of({'XH': '202512340001', 'XFJD': '32.9%'}).creditProgressText,
        '32.9%',
      );
      expect(
        of({'XH': '202512340001', 'XFJD': '32.9'}).creditProgressRatio,
        closeTo(0.329, 1e-9),
      );
      expect(
        of({'XH': '202512340001', 'XFJD': '32.9'}).creditProgressText,
        '32.9%',
      );
      expect(
        of({'XH': '202512340001', 'XFJD': '0.5'}).creditProgressRatio,
        0.5,
      );
      expect(of({'XH': '202512340001', 'XFJD': '0'}).creditProgressRatio, 0);
      expect(of({'XH': '202512340001', 'XFJD': 'NaN%'}).creditProgressRatio, 0);
      expect(
        of({'XH': '202512340001', 'XFJD': 'NaN%'}).creditProgressText,
        '0%',
      );
      expect(of({'XH': '202512340001', 'XFJD': '150%'}).creditProgressRatio, 1);
      expect(
        of({'XH': '202512340001', 'XFJD': '150%'}).creditProgressText,
        '100%',
      );

      expect(
        of({'YHXF': '30', 'YXZXF': '120', 'XFJD': ''}).creditProgressRatio,
        0.25,
      );
      expect(of({'YHXF': '30', 'YXZXF': '120'}).creditProgressText, '25%');
      expect(
        of({'YHXF': '0', 'YXZXF': '0', 'XFJD': ''}).creditProgressRatio,
        0,
      );
      expect(of({'YHXF': '', 'YXZXF': '0', 'XFJD': ''}).creditProgressRatio, 0);
    });

    test('passRateText 兼容空 / NaN / 正常比例', () {
      String text(String v) => _parseAcademic({'KCTGL': v}).passRateText;
      expect(text(''), '--');
      expect(text('NaN'), '--');
      expect(text('1'), '100%');
      expect(text('0.875'), '87.5%');
    });
  });

  group('ScoreRecord & ScoreReport', () {
    test('教务成绩行兼容 display 字段并识别通过状态', () {
      final record = ScoreRecord.fromRow({
        'XNXQDM': '2025-2026-2',
        'KCM': '程序设计',
        'KCH': 'CS1001',
        'ZCJ_DISPLAY': '88',
        'XF': '3',
        'XFJD': '4.0',
        'SFJG_DISPLAY': '及格',
        'KSLXDM_DISPLAY': '期末考试',
      });

      expect(record.term, '2025-2026-2');
      expect(record.courseName, '程序设计');
      expect(record.numericScore, 88);
      expect(record.passed, isTrue);
      expect(record.failed, isFalse);
    });

    test('单科与学期学分格式保留整数、截断两位小数不四舍五入', () {
      expect(
        ScoreRecord.fromRow({'KCM': '程序设计', 'XF': '2.678'}).creditText,
        '2.67',
      );
      expect(ScoreRecord.fromRow({'KCM': '高等数学', 'XF': '3.0'}).creditText, '3');

      ScoreTermSummary summary(double credits) => ScoreTermSummary(
        term: '2025-2026-1',
        total: 3,
        passed: 3,
        failed: 0,
        credits: credits,
        averageScore: 90,
      );
      expect(summary(6).creditsText, '6');
      expect(summary(2.678).creditsText, '2.67');
      expect(summary(4.1).creditsText, '4.10');
    });

    test('成绩报告按学期倒序，并计算学期概览', () {
      final report = ScoreReport(
        records: [
          ScoreRecord.fromRow({
            'XNXQDM': '2024-2025-2',
            'KCM': '旧课',
            'ZCJ': '59',
            'XF': '2',
          }),
          ScoreRecord.fromRow({
            'XNXQDM': '2025-2026-1',
            'KCM': '高数',
            'ZCJ': '90',
            'XF': '4',
          }),
          ScoreRecord.fromRow({
            'XNXQDM': '2025-2026-1',
            'KCM': '英语',
            'ZCJ': '80',
            'XF': '2',
          }),
        ],
        fetchedAt: DateTime(2026, 9, 23),
      );

      expect(report.latestTerm, '2025-2026-1');
      final summary = report.summaryFor(report.latestTerm);
      expect(summary.total, 2);
      expect(summary.passed, 2);
      expect(summary.credits, 6);
      expect(summary.averageScore, 85);
    });

    test('优良中及格等等级成绩也能判断通过', () {
      final record = ScoreRecord.fromRow({'KCM': '体育', 'ZCJ_DISPLAY': '优秀'});
      expect(record.passed, isTrue);
      expect(record.numericScore, 95);
    });

    test('体测标题提取入学届别和次数，60 分及格且未知分数不标红', () {
      final batches = FitnessScoreBatch.fromRows([
        {'PC': '2026年2025级第2次体测成绩', 'ZCJ': '59.9'},
        {'PC': '2025年2025级第一次体测成绩', 'ZCJ': '60 分'},
        {'PC': '未命名批次', 'ZCJ': null},
      ]);
      expect(batches.map((e) => e.displayTitle), [
        '2025级第2次体测',
        '2025级第一次体测',
        '未命名批次',
      ]);
      expect(batches.map((e) => FitnessScoreBatch.passed(e.totals.single)), [
        false,
        true,
        null,
      ]);
      expect(FitnessScoreBatch.passed('NaN'), isNull);
    });
  });

  group('FreeClassroom models', () {
    test('大节按教务 cxjcqk 的行构建，晚上是 9-11 一整块', () {
      final groups = PeriodGroup.fromRows([
        {
          'DJMC': '5-6节',
          'KSJC': 5,
          'JSJC': 6,
          'KSSJ': '13:45',
          'JSSJ': '15:25',
        },
        {
          'DJMC': '1-2节',
          'KSJC': 1,
          'JSJC': 2,
          'KSSJ': '08:00',
          'JSSJ': '09:40',
        },
        {
          'DJMC': '9-11节',
          'KSJC': 9,
          'JSJC': 11,
          'KSSJ': '18:45',
          'JSSJ': '21:20',
        },
      ]);
      expect(groups.map((g) => g.label), ['1-2', '5-6', '9-11']);
      expect(groups.last.periods, [9, 10, 11]);
      expect(groups.first.timeRange, '08:00–09:40');
      expect(groups.first.isOver(DateTime(2026, 9, 22, 9, 39)), isFalse);
      expect(groups.first.isOver(DateTime(2026, 9, 22, 9, 40)), isTrue);
    });

    test('cxjcqk 为空时退回内置五个大节', () {
      final groups = PeriodGroup.fromRows(const []);
      expect(groups.length, 5);
      expect(
        TermCalendar(
          termCode: 'x',
          week: 1,
          weekday: 1,
          groups: groups,
        ).maxPeriod,
        11,
      );
    });

    test('JC 字段只有 1_ 开头才算占用，0_ 与 null 都是空闲', () {
      expect(Classroom.parseOccupation(null), isEmpty);
      expect(Classroom.parseOccupation(''), isEmpty);
      expect(Classroom.parseOccupation('0_04,0_01'), isEmpty);
      expect(Classroom.parseOccupation('0_04,1_01'), ['01']);
      expect(Classroom.parseOccupation('1_01,1_04'), ['01', '04']);
    });

    test('教室行解析：类型 / 座位 / 楼层与逐节空闲', () {
      final room = Classroom.fromRow({
        'JASMC': '文德N101A',
        'JASLXDM_DISPLAY': '多媒体教室',
        'LC': 1,
        'SKZWS': 180,
        'JC1': '0_01',
        'JC2': '0_01',
        'JC5': '1_01',
        'JC6': '1_01',
        'JC11': '0_01',
      }, 11);
      expect(room.type, '多媒体教室');
      expect(room.seats, 180);
      expect(room.floor, 1);
      expect(room.isNonClassroom, isFalse);
      expect(room.isFree(1), isTrue);
      expect(room.isFree(5), isFalse);
      expect(room.occupationOf(5), ['01']);
      const morning = PeriodGroup(
        start: 1,
        end: 2,
        startTime: '08:00',
        endTime: '09:40',
      );
      const afternoon = PeriodGroup(
        start: 5,
        end: 6,
        startTime: '13:45',
        endTime: '15:25',
      );
      expect(room.freeCountIn(morning), 2);
      expect(room.freeCountIn(afternoon), 0);
    });

    test('LC 缺失时从名称推断楼层，办公室类不算教室', () {
      final office = Classroom.fromRow({
        'JASMC': 'N305',
        'JASLXDM_DISPLAY': '教师办公室',
      }, 11);
      expect(office.floor, 3);
      expect(office.isNonClassroom, isTrue);
      expect(office.seats, isNull);
    });

    test('分区取房间号前面的字母，没有就是 null', () {
      String? zoneOf(String name) =>
          Classroom.fromRow({'JASMC': name}, 11).zone;
      expect(zoneOf('文德N101A'), 'N');
      expect(zoneOf('明德S402'), 'S');
      expect(zoneOf('文德C104'), 'C');
      expect(zoneOf('N305'), 'N');
      expect(zoneOf('室外教室-雷丁'), isNull);
      expect(zoneOf('藕舫楼101'), isNull);
    });

    test('ClassroomDay.zones 去重、按 N/C/S 方位排，忽略没有分区的教室', () {
      final day = ClassroomDay(
        date: DateTime(2026, 9, 22),
        building: const Building(code: '1-120', name: '文德楼'),
        calendar: const TermCalendar(
          termCode: '2026-2027-1',
          week: 4,
          weekday: 2,
          groups: PeriodGroup.defaults,
        ),
        rooms: [
          for (final name in [
            '文德S401',
            '文德C104',
            '文德A101',
            '文德N101A',
            '文德N102',
            '室外教室-雷丁',
          ])
            Classroom.fromRow({'JASMC': name}, 11),
        ],
        fetchedAt: DateTime(2026, 9, 22, 8),
      );
      expect(day.zones, ['N', 'C', 'S', 'A']);
    });
  });

  group('小程序注册能力', () {
    test('普通小程序缺少入口或同时声明两种入口时拒绝构造', () {
      expect(
        () => AppManifest(id: 'empty', label: '空入口', color: Colors.blue),
        throwsAssertionError,
      );
      expect(
        () => AppManifest(
          id: 'both',
          label: '双入口',
          color: Colors.blue,
          entry: _entry,
          url: 'https://example.com',
        ),
        throwsAssertionError,
      );
    });

    test('只有 H5 小程序可以声明经校园 VPN 加载网页', () {
      expect(
        () => AppManifest(
          id: 'native-vpn',
          label: '原生走 VPN',
          color: Colors.blue,
          entry: _entry,
          useCampusVpn: true,
        ),
        throwsAssertionError,
      );
      final web = AppManifest(
        id: 'web-vpn',
        label: '网页走 VPN',
        color: Colors.blue,
        url: 'https://example.com',
        useCampusVpn: true,
      );
      expect(web.useCampusVpn, isTrue);
      expect(_card('vpn-card').useCampusVpn, isFalse);
    });

    test('纯卡片不进入宫格或路由，隐藏的详情仍可通过路由访问', () {
      final card = _card('semester');
      final registry = AppRegistry([
        card,
        const AppManifest(
          id: 'detail',
          label: '学习详情',
          color: Colors.blue,
          entry: _entry,
          showInHomeGrid: false,
        ),
        const AppManifest(
          id: 'home',
          label: '首页入口',
          color: Colors.blue,
          entry: _entry,
        ),
      ]);

      expect(card.hasEntry, isFalse);
      expect(card.color, isNull);
      expect(card.showInHomeGrid, isFalse);
      expect(registry.homeGridApps.map((app) => app.id), ['home']);
      expect(registry.studyApps.map((app) => app.id), ['semester']);
      expect(registry.byId.keys, unorderedEquals(['detail', 'home']));
    });

    test('同一 id 即使分属纯卡片与详情也会被拒绝', () {
      expect(
        () => AppRegistry([
          _card('duplicate'),
          const AppManifest(
            id: 'duplicate',
            label: '重复详情',
            color: Colors.blue,
            entry: _entry,
          ),
        ]),
        throwsArgumentError,
      );
      expect(
        () => AppRegistry([_card('duplicate'), _card('duplicate')]),
        throwsArgumentError,
      );
    });

    test('学习顺序独立于登记顺序，同序按 id 稳定排列', () {
      final registry = AppRegistry([
        _card('late', order: 30),
        _card('second', order: 20),
        _card('first', order: 20),
        _card('early', order: 10),
      ]);
      expect(registry.studyApps.map((app) => app.id), [
        'early',
        'first',
        'second',
        'late',
      ]);
    });

    test('构造后不受源列表增删影响，派生集合不能被外部修改', () {
      final source = [_card('original')];
      final registry = AppRegistry(source);
      source.clear();

      expect(registry.apps.single.id, 'original');
      expect(() => registry.apps.clear(), throwsUnsupportedError);
      expect(() => registry.studyApps.clear(), throwsUnsupportedError);
      expect(() => registry.homeGridApps.clear(), throwsUnsupportedError);
      expect(() => registry.byId.clear(), throwsUnsupportedError);
    });

    test('实际工具箱保持五张卡片及十三个宫格入口', () {
      expect(appRegistry.studyApps.map((app) => app.id), [
        'student-info',
        'academic',
        'scores',
        'innovation-credit',
        'labor-score',
      ]);
      expect(appRegistry.homeGridApps, hasLength(13));
      final aolan = appRegistry.byId['aolan'];
      expect(aolan?.label, '奥蓝');
      expect(aolan?.hasEntry, isTrue);
      expect(aolan?.isWeb, isFalse);
      expect(aolan?.entry, isNotNull);
      expect(aolan?.url, isNull);
      expect(aolan?.requiresPortal, isFalse);
      expect(aolan?.useCampusVpn, isFalse);
      final whatToEat = appRegistry.byId['what-to-eat'];
      expect(whatToEat?.label, '吃什么');
      expect(whatToEat?.hasEntry, isTrue);
      expect(whatToEat?.isWeb, isFalse);
      expect(whatToEat?.entry, isNotNull);
      expect(whatToEat?.url, isNull);
      expect(whatToEat?.requiresPortal, isFalse);
      expect(whatToEat?.useCampusVpn, isFalse);
      expect(appRegistry.byId.containsKey('student-info'), isFalse);
      expect(appRegistry.byId.containsKey('academic'), isFalse);
      for (final id in [
        'scores',
        'innovation-credit',
        'labor-score',
        'credit-categories',
        'academic-plan',
      ]) {
        expect(appRegistry.byId[id]?.hasEntry, isTrue);
      }
    });
  });

  group('门户绑定变化分发', () {
    for (final bound in [true, false]) {
      test('${bound ? '绑定' : '解绑'}默认刷新工具箱卡片与学习卡片，同一回调不重复', () async {
        final refreshed = <String>[];
        Future<void> sharedRefresh() async => refreshed.add('shared');
        final registry = AppRegistry([
          AppManifest(
            id: 'both-cards',
            label: '两类卡片',
            color: Colors.blue,
            entry: _entry,
            homeCard: (_) => const Text('工具箱卡片'),
            onHomeRefresh: () async => refreshed.add('home'),
            studyCard: StudyCardContribution(
              builder: (_) => const Text('学习卡片'),
              order: 0,
              onRefresh: () async => refreshed.add('study'),
            ),
          ),
          AppManifest(
            id: 'shared-callback',
            label: '共享刷新',
            color: Colors.blue,
            entry: _entry,
            homeCard: (_) => const Text('工具箱卡片'),
            onHomeRefresh: sharedRefresh,
            studyCard: StudyCardContribution(
              builder: (_) => const Text('学习卡片'),
              order: 0,
              onRefresh: sharedRefresh,
            ),
          ),
          _card('card-only', onRefresh: () async => refreshed.add('card-only')),
        ]);

        expect(await registry.notifyPortalBindingChanged(bound: bound), isTrue);
        expect(
          refreshed,
          unorderedEquals(['home', 'study', 'shared', 'card-only']),
        );
      });

      test('${bound ? '绑定' : '解绑'}显式回调优先，普通与纯卡片模块都能接收状态', () async {
        final received = <(String, bool)>[];
        Future<void> unexpectedRefresh() async => fail('显式处理后不应再次刷新卡片');
        final registry = AppRegistry([
          AppManifest(
            id: 'explicit',
            label: '显式处理',
            color: Colors.blue,
            entry: _entry,
            homeCard: (_) => const Text('工具箱卡片'),
            onHomeRefresh: unexpectedRefresh,
            studyCard: StudyCardContribution(
              builder: (_) => const Text('学习卡片'),
              order: 0,
              onRefresh: unexpectedRefresh,
            ),
            onPortalBindingChanged: (value) async =>
                received.add(('app', value)),
          ),
          _card(
            'explicit-card',
            onRefresh: unexpectedRefresh,
            onPortalBindingChanged: (value) async =>
                received.add(('card', value)),
          ),
        ]);

        expect(await registry.notifyPortalBindingChanged(bound: bound), isTrue);
        expect(received, unorderedEquals([('app', bound), ('card', bound)]));
      });
    }

    test('只调用实际卡片的刷新，没有订阅或静态卡片时直接成功', () async {
      final registry = AppRegistry([
        _card('static'),
        AppManifest(
          id: 'entry-only',
          label: '仅入口',
          color: Colors.blue,
          entry: _entry,
          onHomeRefresh: () async => fail('没有工具箱卡片不应调用其刷新'),
        ),
      ]);

      expect(await registry.notifyPortalBindingChanged(bound: true), isTrue);
      expect(await registry.notifyPortalBindingChanged(bound: false), isTrue);
      expect(
        await AppRegistry([]).notifyPortalBindingChanged(bound: true),
        isTrue,
      );
    });

    test('并发启动所有处理，最后一项完成前不结束', () async {
      final started = <String>[];
      final first = Completer<void>();
      final second = Completer<void>();
      final registry = AppRegistry([
        _card(
          'first',
          onPortalBindingChanged: (_) {
            started.add('first');
            return first.future;
          },
        ),
        _card(
          'second',
          onRefresh: () {
            started.add('second');
            return second.future;
          },
        ),
      ]);

      var completed = false;
      final notification = registry
          .notifyPortalBindingChanged(bound: true)
          .then((success) {
            completed = true;
            return success;
          });
      expect(started, unorderedEquals(['first', 'second']));
      expect(completed, isFalse);

      second.complete();
      await Future<void>.value();
      expect(completed, isFalse);
      first.complete();
      expect(await notification, isTrue);
    });

    for (final asynchronous in [false, true]) {
      test('${asynchronous ? '异步' : '同步'}异常不阻断其他处理，等待全部后返回失败', () async {
        final remaining = Completer<void>();
        var remainingStarted = false;
        Future<void> broken() {
          final error = StateError('合成绑定通知失败');
          if (asynchronous) return Future<void>.error(error);
          throw error;
        }

        final registry = AppRegistry([
          _card(
            'broken',
            onRefresh: asynchronous ? broken : null,
            onPortalBindingChanged: asynchronous ? null : (_) => broken(),
          ),
          _card(
            'remaining',
            onRefresh: () {
              remainingStarted = true;
              return remaining.future;
            },
          ),
        ]);

        var completed = false;
        final notification = registry
            .notifyPortalBindingChanged(bound: false)
            .then((success) {
              completed = true;
              return success;
            });
        expect(remainingStarted, isTrue);
        await Future<void>.value();
        expect(completed, isFalse);
        remaining.complete();
        expect(await notification, isFalse);
      });
    }
  });

  group('学分格式与学分分类模型', () {
    test('formatCreditValue 截断两位不四舍五入，parseCreditValue 兼容数字与字符串', () {
      expect(formatCreditValue(2), '2');
      expect(formatCreditValue(2.5), '2.50');
      expect(formatCreditValue(1.999), '1.99');
      expect(formatCreditValue(0.005), '0.00');
      expect(formatCreditValue(12.345), '12.34');
      expect(parseCreditValue(3), 3.0);
      expect(parseCreditValue(' 1.5 '), 1.5);
      expect(parseCreditValue(''), isNull);
      expect(parseCreditValue('abc'), isNull);
      expect(parseCreditValue(double.nan), isNull);
      expect(parseCreditValue(double.infinity), isNull);
    });

    test('CreditCategoriesOverview 解析要求树：已获优先取 earned，缺失回落 taken，差距与达标正确', () {
      final overview = CreditCategoriesOverview.fromApi(
        planInfo: const {'PYFADM': 'PLAN-1', 'PYFAMC': '合成培养方案'},
        datas: const {
          'calculatedTime': '2026-12-01',
          'outEducationalProgramCompletedCredits': 4,
          'fanbx': {
            'id': 'root',
            'name': '毕业要求',
            'creditsRequired': 160,
            'creditsTaken': 80,
            'creditsEarned': 76.5,
            'children': [
              {
                'id': 'c1',
                'name': '通识教育',
                'creditsRequired': 40,
                'creditsTaken': 30,
                'children': [
                  {
                    'id': 'c1-1',
                    'name': '思政课程',
                    'creditsRequired': 16,
                    'creditsEarned': 18,
                    'checkCourseVOS': [
                      {
                        'courseName': '合成课程A',
                        'credit': 3,
                        'passed': true,
                        'courseNature': '必修',
                        'schoolYearTerms': ['2025-2026-1', '2025-2026-2'],
                      },
                      {
                        'courseName': '合成课程B',
                        'credit': '2.5',
                        'passed': false,
                        'courseNature': '选修',
                        'schoolYearTerms': '2026-2027-1',
                      },
                    ],
                  },
                ],
              },
              {
                'id': 'c2',
                'name': '专业教育',
                'creditsRequired': 60,
                'creditsTaken': '20',
                'creditsEarned': 12.5,
                'data': [
                  {
                    'KCM': '合成课程C',
                    'XF': 4,
                    'SFJG': '是',
                    'XKXNXQDM_DISPLAY': '2025-2026-1',
                    'KCXZDM_DISPLAY': '必修',
                  },
                  {'KCM': '合成课程D', 'XF': 1, 'SFJG': '否'},
                ],
              },
              {'id': 'c3', 'name': '无要求分类', 'creditsEarned': 2},
            ],
          },
        },
        fetchedAt: DateTime(2026, 12, 1),
      );

      expect(overview.planId, 'PLAN-1');
      expect(overview.planName, '合成培养方案');
      expect(overview.categories, hasLength(3));
      expect(overview.requiredCredits, 160);
      expect(overview.earnedCredits, 76.5);
      expect(overview.gap, closeTo(83.5, 1e-9));
      expect(overview.isMet, isFalse);
      expect(overview.progress, closeTo(76.5 / 160, 1e-9));
      expect(overview.outOfProgramCredits, 4);
      expect(overview.calculatedTime, '2026-12-01');

      final general = overview.categories[0];
      expect(general.earnedCredits, 30);
      expect(general.takenCredits, 30);
      expect(general.gap, 10);
      expect(general.gapText, '还差 10 学分');
      expect(general.isMet, isFalse);
      expect(general.hasRequirement, isTrue);
      expect(general.isUnmet, isTrue);
      expect(general.hasDetails, isTrue);
      final politics = general.children.single;
      expect(politics.name, '思政课程');
      expect(politics.isMet, isTrue);
      expect(politics.hasRequirement, isTrue);
      expect(politics.isUnmet, isFalse);
      expect(politics.gap, 0);
      expect(politics.gapText, '已达标');
      expect(politics.progress, 1);
      expect(politics.courses, hasLength(2));
      expect(politics.courses.first.name, '合成课程A');
      expect(politics.courses.first.creditText, '3 学分');
      expect(politics.courses.first.passed, isTrue);
      expect(politics.courses.first.isPassed, isTrue);
      expect(politics.courses.first.isFailed, isFalse);
      expect(politics.courses.first.term, '2025-2026-1、2025-2026-2');
      expect(politics.courses.last.passed, isFalse);
      expect(politics.courses.last.isPassed, isFalse);
      expect(politics.courses.last.isFailed, isTrue);
      expect(politics.courses.last.term, '2026-2027-1');

      final major = overview.categories[1];
      expect(major.earnedCredits, 12.5);
      expect(major.earnedText, '12.50');
      expect(major.gapText, '还差 47.50 学分');
      expect(major.takenCredits, 20);
      expect(major.courses, hasLength(2));
      expect(major.courses.first.term, '2025-2026-1');
      expect(major.courses.first.passed, isTrue);
      expect(major.courses.last.passed, isFalse);

      final optional = overview.categories[2];
      expect(optional.requiredCredits, isNull);
      expect(optional.gap, 0);
      expect(optional.isMet, isFalse);
      expect(optional.hasRequirement, isFalse);
      expect(optional.isUnmet, isFalse);
      expect(optional.progress, 0);
      expect(optional.gapText, '要求待定');
      expect(optional.hasDetails, isFalse);

      final restored = CreditCategoriesOverview.fromJson(
        overview.toJson(),
        fetchedAt: overview.fetchedAt,
      );
      expect(restored.planId, overview.planId);
      expect(restored.planName, overview.planName);
      expect(restored.earnedCredits, overview.earnedCredits);
      expect(restored.categories.map((c) => c.name), ['通识教育', '专业教育', '无要求分类']);
      expect(restored.categories[0].children.single.courses.last.name, '合成课程B');
    });

    test('CreditCategoriesOverview 缺少 fanbx 时抛 FormatException，进度值始终有限', () {
      expect(
        () => CreditCategoriesOverview.fromApi(
          planInfo: const {},
          datas: const {},
          fetchedAt: DateTime(2026),
        ),
        throwsFormatException,
      );
      final met = CreditCategory.fromApi(const {
        'id': 'x',
        'name': '合成分类',
        'creditsRequired': 10,
        'creditsEarned': 12,
      }, name: '合成分类');
      expect(met.isMet, isTrue);
      expect(met.hasRequirement, isTrue);
      expect(met.isUnmet, isFalse);
      expect(met.gap, 0);
      expect(met.progress, 1);
      final zero = CreditCategory.fromApi(const {
        'id': 'y',
        'name': '零要求',
        'creditsRequired': 0,
        'creditsEarned': 5,
      }, name: '零要求');
      expect(zero.isMet, isFalse);
      expect(zero.hasRequirement, isFalse);
      expect(zero.isUnmet, isFalse);
      expect(zero.gapText, '无硬性要求');
      expect(zero.progress, 0);
    });

    test('CreditCategoriesApi 先取本人方案再按方案查询学分要求，缺失方案明确报错', () async {
      final requests = <(String, Object?)>[];
      addTearDown(() => CreditCategoriesApi.debugExecutor = null);
      CreditCategoriesApi.debugExecutor = _FakeExecutor((options) {
        requests.add((options.uri.path, options.data));
        if (options.uri.path.endsWith('/queryXsjbxx.do')) {
          return _jsonResponse(options, {
            'code': '0',
            'datas': {
              'queryXsjbxx': {
                'faArr': [
                  {'PYFADM': 'PLAN-1', 'PYFAMC': '合成培养方案'},
                ],
              },
            },
          });
        }
        return _jsonResponse(options, {
          'code': '0',
          'datas': {
            'fanbx': {
              'id': 'root',
              'name': '毕业要求',
              'creditsRequired': 100,
              'creditsEarned': 40,
              'children': [
                {
                  'id': 'c1',
                  'name': '通识',
                  'creditsRequired': 50,
                  'creditsEarned': 20,
                },
              ],
            },
          },
        });
      });

      final overview = await CreditCategoriesApi.fetch();
      expect(requests, hasLength(2));
      expect(requests[0].$1, contains('/JWAPP'.toLowerCase()));
      expect(requests[0].$1, endsWith('/queryXsjbxx.do'));
      expect(requests[1].$1, endsWith('/queryXyzhbx.do'));
      expect(requests[1].$2, 'PYFADM=PLAN-1&SCLX=04');
      expect(overview.planName, '合成培养方案');
      expect(overview.categories.single.name, '通识');
      expect(overview.gap, 60);

      CreditCategoriesApi.debugExecutor = _FakeExecutor(
        (options) => _jsonResponse(options, {
          'code': '0',
          'datas': {
            'queryXsjbxx': {
              'faArr': [
                {'PYFADM': '', 'PYFAMC': '无编号'},
              ],
            },
          },
        }),
      );
      await expectLater(
        CreditCategoriesApi.fetch(),
        throwsA(
          isA<DiagnosticException>().having(
            (error) => error.code,
            'code',
            'response_plan_missing',
          ),
        ),
      );

      CreditCategoriesApi.debugExecutor = _FakeExecutor(
        (options) => _jsonResponse(options, {'code': '1', 'msg': '合成业务拒绝'}),
      );
      await expectLater(
        CreditCategoriesApi.fetch(),
        throwsA(
          isA<DiagnosticException>().having(
            (error) => error.code,
            'code',
            'service_rejected',
          ),
        ),
      );

      CreditCategoriesApi.debugExecutor = _FakeExecutor(
        (options) => _jsonResponse(options, 'not-json'),
      );
      await expectLater(
        CreditCategoriesApi.fetch(),
        throwsA(
          isA<DiagnosticException>().having(
            (error) => error.code,
            'code',
            'response_invalid_json',
          ),
        ),
      );

      CreditCategoriesApi.debugExecutor = _FakeExecutor((options) {
        if (options.uri.path.endsWith('/queryXsjbxx.do')) {
          return _jsonResponse(options, {
            'code': '0',
            'datas': {
              'queryXsjbxx': {
                'faArr': [
                  {'PYFADM': 'PLAN-1', 'PYFAMC': '合成培养方案'},
                ],
              },
            },
          });
        }
        return _jsonResponse(options, {
          'code': '0',
          'datas': {'calculatedTime': '2026-12-01'},
        });
      });
      await expectLater(
        CreditCategoriesApi.fetch(),
        throwsA(
          isA<DiagnosticException>().having(
            (error) => error.code,
            'code',
            'response_schema_mismatch',
          ),
        ),
      );
    });
  });

  group('AcademicPlan 模型与接口', () {
    test('按 XNXQ 分学期、学期与课程排序并汇总学分，保留完整方案信息且不存学号姓名', () {
      final plan = AcademicPlan.fromApi(
        personal: const {
          'PYFADM': 'PLAN-1',
          'PYFAMC': '2025级合成专业本科培养方案（普通班）',
          'ZYDM_DISPLAY': '合成专业',
          'XZNJ_DISPLAY': '2025',
          'XDLXDM_DISPLAY': '普通本科',
          'YXDM_DISPLAY': '合成学院',
          'XZNX': '4',
          'ZSYQXF': 165,
          'YWCXF': 30.5,
          'XH': '202512340001',
          'XM': '测试学生',
        },
        detail: const {'PYFADM': 'PLAN-1', 'XZNX': 4, 'DWDM_DISPLAY': '合成学院'},
        courses: const [
          {
            'KCM': '合成课程B',
            'KCH': 'B',
            'XF': '2.5',
            'XNXQ': '2025-2026-2',
            'XNXQ_DISPLAY': '2025-2026-2',
            'XDXQ': '2',
            'KZM': '专业必修',
            'KCXZDM_DISPLAY': '必修',
            'KCLBDM_DISPLAY': '专业基础',
            'KKDWDM_DISPLAY': '合成学院',
            'PX': '2',
            'SFZGKC': '是',
            'BZ': '合成备注',
          },
          {
            'KCM': '合成课程A',
            'KCH': 'A',
            'XF': 3,
            'XNXQ': '2025-2026-1',
            'XNXQ_DISPLAY': '2025-2026-1',
            'XDXQ': 1,
            'PX': 1,
          },
          {
            'KCM': '合成课程C',
            'KCH': 'C',
            'XF': '1.5',
            'XNXQ': '2025-2026-1',
            'XNXQ_DISPLAY': '2025-2026-1',
            'XDXQ': 1,
            'PX': 2,
          },
          {
            'KCM': '未排课课程',
            'KCH': 'D',
            'XF': '',
            'XNXQ': null,
            'XNXQ_DISPLAY': null,
          },
        ],
        fetchedAt: DateTime(2026, 12, 1),
      );
      expect(plan.name, '2025级合成专业本科培养方案（普通班）');
      expect(plan.major, '合成专业');
      expect(plan.grade, '2025');
      expect(plan.educationType, '普通本科');
      expect(plan.department, '合成学院');
      expect(plan.durationYears, 4);
      expect(plan.minCredits, 165);
      expect(plan.completedCredits, 30.5);
      expect(plan.minCreditsText, '165 学分');
      expect(plan.completedCreditsText, '30.50 学分');
      expect(plan.terms.map((t) => t.code), [
        '2025-2026-1',
        '2025-2026-2',
        '未安排学期',
      ]);
      expect(plan.terms.first.courses.map((c) => c.name), ['合成课程A', '合成课程C']);
      expect(plan.terms.first.count, 2);
      expect(plan.terms.first.totalCredits, 4.5);
      expect(plan.terms.first.creditsText, '4.50');
      final second = plan.terms[1].courses.single;
      expect(second.creditText, '2.50 学分');
      expect(second.isMajor, isTrue);
      expect(second.note, '合成备注');
      expect(second.groupName, '专业必修');
      expect(plan.courseCount, 4);
      expect(plan.totalPlannedCredits, 7.0);
      expect(plan.toJson().containsKey('XH'), isFalse);
      expect(plan.toJson().containsKey('XM'), isFalse);

      final restored = AcademicPlan.fromJson(
        plan.toJson(),
        fetchedAt: plan.fetchedAt,
      );
      expect(restored.planId, 'PLAN-1');
      expect(restored.name, plan.name);
      expect(
        restored.terms.map((t) => t.display),
        plan.terms.map((t) => t.display),
      );
      expect(restored.terms.first.courses.first.name, '合成课程A');
    });

    test('缺少 PYFADM 时抛 FormatException；课程学分缺失不参与合计', () {
      expect(
        () => AcademicPlan.fromApi(
          personal: const {'PYFAMC': '无编号'},
          detail: null,
          courses: const [],
          fetchedAt: DateTime(2026),
        ),
        throwsFormatException,
      );
      final empty = AcademicPlan.fromApi(
        personal: const {'PYFADM': 'P', 'PYFAMC': '方案'},
        detail: null,
        courses: const [
          {
            'KCM': '无学分课程',
            'XNXQ': '2025-2026-1',
            'XNXQ_DISPLAY': '2025-2026-1',
          },
        ],
        fetchedAt: DateTime(2026),
      );
      expect(empty.terms.single.totalCredits, 0);
      expect(empty.terms.single.courses.single.creditText, '--');
      expect(empty.minCreditsText, '--');
    });

    test('AcademicPlanApi 读取本人方案与计划课程，补充信息失败只降级', () async {
      final requests = <(String, Object?)>[];
      addTearDown(() => AcademicPlanApi.debugExecutor = null);
      AcademicPlanApi.debugExecutor = _FakeExecutor((options) {
        requests.add((options.uri.path, options.data));
        if (options.uri.path.endsWith('/grpyfacx.do')) {
          return _jsonResponse(options, {
            'code': '0',
            'datas': {
              'grpyfacx': {
                'rows': [
                  {
                    'PYFADM': 'PLAN-1',
                    'PYFAMC': '合成专业培养方案',
                    'ZYDM_DISPLAY': '合成专业',
                    'XZNJ_DISPLAY': '2025',
                    'XDLXDM_DISPLAY': '普通本科',
                    'ZSYQXF': 160,
                    'YWCXF': 20,
                  },
                ],
              },
            },
          });
        }
        if (options.uri.path.endsWith('/qxpyfacx.do')) {
          return _jsonResponse(options, {
            'code': '0',
            'datas': {
              'qxpyfacx': {
                'rows': [
                  {'PYFADM': 'PLAN-1', 'PYFAMC': '合成专业培养方案', 'XZNX': 4},
                ],
              },
            },
          });
        }
        if (options.uri.path.endsWith('/kzcx.do')) {
          return _jsonResponse(options, {
            'code': '0',
            'datas': {
              'kzcx': {
                'rows': [
                  {
                    'KZH': 'G1',
                    'KZM': '专业必修',
                    'ZSXDXF': '3.5',
                    'KZLXDM_DISPLAY': '必修课组',
                    'PX': '1',
                  },
                  {
                    'KZH': 'G2',
                    'FKZH': 'G1',
                    'KZM': '四史教育',
                    'ZSXDXF': '1',
                    'KZLXDM_DISPLAY': '选修课组',
                    'PX': '2',
                  },
                ],
              },
            },
          });
        }
        if (options.uri.path.endsWith('/kzkccx.do')) {
          return _jsonResponse(options, {
            'code': '0',
            'datas': {
              'kzkccx': {
                'rows': [
                  {
                    'KCM': '合成课程A',
                    'KCH': 'A',
                    'XF': '3.5',
                    'XNXQ': '2025-2026-1',
                    'XNXQ_DISPLAY': '2025-2026-1',
                    'XDXQ': '1',
                    'PX': '1',
                    'KZM': '专业必修',
                  },
                ],
              },
            },
          });
        }
        return _jsonResponse(options, {'code': '0', 'datas': {}});
      });

      final plan = await AcademicPlanApi.fetch();
      expect(requests.map((r) => r.$1.split('/').last).toSet(), {
        'grpyfacx.do',
        'qxpyfacx.do',
        'kzcx.do',
        'kzkccx.do',
      });
      for (final body in requests.skip(1)) {
        expect(body.$2, 'PYFADM=PLAN-1');
      }
      expect(plan.name, '合成专业培养方案');
      expect(plan.major, '合成专业');
      expect(plan.durationYears, 4);
      expect(plan.groups, hasLength(2));
      expect(plan.groups.first.parentKey, isEmpty);
      expect(plan.groups.first.requiredCredits, 3.5);
      expect(plan.groups.last.key, 'G2');
      expect(plan.groups.last.parentKey, 'G1');
      expect(plan.groups.last.name, '四史教育');
      expect(plan.groups.last.requiredCredits, 1);
      expect(plan.terms.single.courses.single.name, '合成课程A');

      // 方案详情与课组返回 503 / 缺数据列表：降级但计划课程仍正常返回。
      AcademicPlanApi.debugExecutor = _FakeExecutor((options) {
        if (options.uri.path.endsWith('/grpyfacx.do')) {
          return _jsonResponse(options, {
            'code': '0',
            'datas': {
              'grpyfacx': {
                'rows': [
                  {'PYFADM': 'PLAN-1', 'PYFAMC': '合成专业培养方案'},
                ],
              },
            },
          });
        }
        if (options.uri.path.endsWith('/qxpyfacx.do')) {
          return Response<dynamic>(
            requestOptions: options,
            statusCode: 503,
            data: '合成维护',
          );
        }
        if (options.uri.path.endsWith('/kzcx.do')) {
          return _jsonResponse(options, {'code': '0', 'datas': {}});
        }
        return _jsonResponse(options, {
          'code': '0',
          'datas': {
            'kzkccx': {
              'rows': [
                {
                  'KCM': '合成课程B',
                  'XF': 2,
                  'XNXQ': '2025-2026-2',
                  'XNXQ_DISPLAY': '2025-2026-2',
                },
              ],
            },
          },
        });
      });
      final degraded = await AcademicPlanApi.fetch();
      expect(degraded.durationYears, isNull);
      expect(degraded.terms.single.courses.single.name, '合成课程B');

      // 本人没有绑定培养方案时明确报错。
      AcademicPlanApi.debugExecutor = _FakeExecutor(
        (options) => _jsonResponse(options, {
          'code': '0',
          'datas': {
            'grpyfacx': {'rows': []},
          },
        }),
      );
      await expectLater(
        AcademicPlanApi.fetch(),
        throwsA(
          isA<DiagnosticException>().having(
            (error) => error.code,
            'code',
            'response_plan_missing',
          ),
        ),
      );

      // 计划课程缺少 rows 列表时整体失败，不把缺字段当作空学期。
      AcademicPlanApi.debugExecutor = _FakeExecutor((options) {
        if (options.uri.path.endsWith('/grpyfacx.do')) {
          return _jsonResponse(options, {
            'code': '0',
            'datas': {
              'grpyfacx': {
                'rows': [
                  {'PYFADM': 'PLAN-1', 'PYFAMC': '合成专业培养方案'},
                ],
              },
            },
          });
        }
        return _jsonResponse(options, {'code': '0', 'datas': {}});
      });
      await expectLater(
        AcademicPlanApi.fetch(),
        throwsA(
          isA<DiagnosticException>().having(
            (error) => error.code,
            'code',
            'response_rows_missing',
          ),
        ),
      );

      // 方案详情返回 4xx 不会被可选降级吞掉；无效 JSON 明确标记。
      AcademicPlanApi.debugExecutor = _FakeExecutor((options) {
        if (options.uri.path.endsWith('/grpyfacx.do')) {
          return _jsonResponse(options, {
            'code': '0',
            'datas': {
              'grpyfacx': {
                'rows': [
                  {'PYFADM': 'PLAN-1', 'PYFAMC': '合成专业培养方案'},
                ],
              },
            },
          });
        }
        if (options.uri.path.endsWith('/qxpyfacx.do')) {
          return Response<dynamic>(
            requestOptions: options,
            statusCode: 400,
            data: '合成请求错误',
          );
        }
        if (options.uri.path.endsWith('/kzkccx.do')) {
          return _jsonResponse(options, {
            'code': '0',
            'datas': {
              'kzkccx': {
                'rows': [
                  {
                    'KCM': '合成课程A',
                    'XF': 2,
                    'XNXQ': '2025-2026-1',
                    'XNXQ_DISPLAY': '2025-2026-1',
                  },
                ],
              },
            },
          });
        }
        return _jsonResponse(options, {'code': '0', 'datas': {}});
      });
      await expectLater(
        AcademicPlanApi.fetch(),
        throwsA(
          isA<DiagnosticException>().having(
            (error) => error.code,
            'code',
            'http_status_rejected',
          ),
        ),
      );

      AcademicPlanApi.debugExecutor = _FakeExecutor(
        (options) => _jsonResponse(options, 'not-json'),
      );
      await expectLater(
        AcademicPlanApi.fetch(),
        throwsA(
          isA<DiagnosticException>().having(
            (error) => error.code,
            'code',
            'response_invalid_json',
          ),
        ),
      );
    });

    test('培养计划课程按课程号优先匹配已获学分，缺号时回退课程名并可区分未知状态', () {
      AcademicPlanCourse course({required String name, required String code}) =>
          AcademicPlanCourse.fromApi({
            'KCM': name,
            'KCH': code,
            'XNXQ': '2025-2026-1',
            'XNXQ_DISPLAY': '2025-2026-1',
          });

      final coded = course(name: '合成课程A', code: 'CS1001');
      expect(coded.creditStatus(null), AcademicPlanCourseCreditStatus.unknown);
      expect(
        coded.creditStatus(const []),
        AcademicPlanCourseCreditStatus.notEarned,
      );
      expect(
        coded.creditStatus(const [
          EarnedCourse(code: ' cs 1001 ', name: '成绩表里的别名'),
        ]),
        AcademicPlanCourseCreditStatus.earned,
      );
      // 课程号都存在但不同，不用同名课程误判为已获学分。
      expect(
        coded.creditStatus(const [EarnedCourse(code: 'CS9999', name: '合成课程A')]),
        AcademicPlanCourseCreditStatus.notEarned,
      );

      final noCode = course(name: '合成 课程B', code: '');
      expect(
        noCode.creditStatus(const [
          EarnedCourse(code: 'CS2002', name: '合成课程B'),
        ]),
        AcademicPlanCourseCreditStatus.earned,
      );
      final scoreWithoutCode = course(name: '合成课程C', code: 'CS3003');
      expect(
        scoreWithoutCode.creditStatus(const [
          EarnedCourse(code: '', name: '合成课程C'),
        ]),
        AcademicPlanCourseCreditStatus.earned,
      );
    });

    test('培养计划课组进度：同一课组达到学分要求即完成，已获学分按子树去重汇总', () {
      AcademicPlan build(List<Map<String, dynamic>> groups) =>
          AcademicPlan.fromApi(
            personal: const {'PYFADM': 'PLAN-1', 'PYFAMC': '合成培养方案'},
            detail: null,
            groups: groups,
            courses: const [
              {
                'KCM': '合成四史一',
                'KCH': 'H1',
                'XF': '1',
                'XNXQ': '2025-2026-1',
                'XNXQ_DISPLAY': '2025-2026-1',
                'KZH': 'G2',
                'KZM': '四史教育',
              },
              {
                'KCM': '合成四史二',
                'KCH': 'H2',
                'XF': '1',
                'XNXQ': '2025-2026-1',
                'XNXQ_DISPLAY': '2025-2026-1',
                'KZH': 'G2',
                'KZM': '四史教育',
              },
              {
                'KCM': '合成四史三',
                'KCH': 'H3',
                'XF': '1',
                'XNXQ': '2025-2026-1',
                'XNXQ_DISPLAY': '2025-2026-1',
                'KZH': 'G2',
                'KZM': '四史教育',
              },
              {
                'KCM': '合成四史四',
                'KCH': 'H4',
                'XF': '1',
                'XNXQ': '2025-2026-2',
                'XNXQ_DISPLAY': '2025-2026-2',
                'KZH': 'G2',
                'KZM': '四史教育',
              },
            ],
            fetchedAt: DateTime(2026, 12, 1),
          );

      const groups = [
        {'KZH': 'G1', 'KZM': '通识选修', 'ZSXDXF': 2},
        {'KZH': 'G2', 'FKZH': 'G1', 'KZM': '四史教育', 'ZSXDXF': 1},
      ];
      final plan = build(
        groups.map((row) => Map<String, dynamic>.from(row)).toList(),
      );
      final courses = [for (final term in plan.terms) ...term.courses];
      final first = courses.first;
      expect(plan.groups, hasLength(2));
      expect(plan.groupForCourse(first)?.name, '四史教育');

      // 只通过四选一中的一门，四史教育 1 学分即满足；通识父课组累计到 1/2。
      const earnedOne = [EarnedCourse(code: 'H2', name: '成绩表里的别名')];
      final groupProgress = plan.groupProgressForCourse(first, earnedOne)!;
      expect(groupProgress.group.key, 'G2');
      expect(groupProgress.earnedCredits, 1);
      expect(groupProgress.completed, isTrue);
      expect(groupProgress.unknown, isFalse);
      expect(groupProgress.remainingCredits, 0);
      expect(
        first.creditStatus(earnedOne),
        AcademicPlanCourseCreditStatus.notEarned,
      );

      final parentProgress = plan.groupProgressForCourse(first, const [
        EarnedCourse(code: 'H3', name: '合成四史三'),
      ])!;
      expect(parentProgress.group.key, 'G2');
      expect(parentProgress.completed, isTrue);

      // 课组没有学分要求时沿父课组检查；同一课程重复出现在计划里只计一次。
      final parentRequired = build([
        {'KZH': 'G1', 'KZM': '通识选修', 'ZSXDXF': 2},
        {'KZH': 'G2', 'FKZH': 'G1', 'KZM': '四史教育', 'ZSXDXF': 0},
      ]);
      final parentPlan = parentRequired.groupProgressForCourse(
        parentRequired.terms.first.courses.first,
        const [
          EarnedCourse(code: 'H1', name: '合成四史一'),
          EarnedCourse(code: 'H1', name: '合成四史一'),
        ],
      )!;
      expect(parentPlan.group.key, 'G1');
      expect(parentPlan.earnedCredits, 1);
      expect(parentPlan.completed, isFalse);
      expect(parentPlan.remainingCredits, 1);

      // 成绩不可用时进度未知，不能误判为完成。
      final unknown = plan.groupProgressForCourse(first, null)!;
      expect(unknown.unknown, isTrue);
      expect(unknown.completed, isFalse);

      // 没有课组信息或课组没有要求时返回 null。
      final noGroups = AcademicPlan.fromApi(
        personal: const {'PYFADM': 'PLAN-1', 'PYFAMC': '合成培养方案'},
        detail: null,
        courses: const [
          {
            'KCM': '合成课程A',
            'KCH': 'A',
            'XF': '2',
            'XNXQ': '2025-2026-1',
            'XNXQ_DISPLAY': '2025-2026-1',
          },
        ],
        fetchedAt: DateTime(2026, 12, 1),
      );
      expect(
        noGroups.groupProgressForCourse(
          noGroups.terms.single.courses.single,
          const [],
        ),
        isNull,
      );

      final restored = AcademicPlan.fromJson(
        plan.toJson(),
        fetchedAt: plan.fetchedAt,
      );
      expect(restored.groups.map((g) => g.key), ['G1', 'G2']);
      expect(restored.groups.last.parentKey, 'G1');
      expect(restored.terms.first.courses.first.groupKey, 'G2');
    });

    test('ScoreCourseCreditSource 只返回及格课程，成绩不可用时返回 null', () async {
      final initial = ScoreReport(
        records: [
          ScoreRecord.fromRow({
            'KCM': '合成课程A',
            'KCH': 'CS1001',
            'ZCJ': '88',
            'XF': '3',
          }),
          ScoreRecord.fromRow({
            'KCM': '合成课程B',
            'KCH': 'CS1002',
            'ZCJ': '45',
            'XF': '2',
          }),
        ],
        fetchedAt: DateTime.now(),
      );
      var fetches = 0;
      final score = ScoreController.forTesting(
        readCache: () async => initial,
        saveCache: (_) async {},
        fetch: () async {
          fetches++;
          return ScoreReport(
            records: [
              ScoreRecord.fromRow({
                'KCM': '合成课程B',
                'KCH': 'CS1002',
                'ZCJ': '76',
                'XF': '2',
              }),
            ],
            fetchedAt: DateTime.now(),
          );
        },
        bindingCheck: () async => true,
      );
      addTearDown(score.dispose);
      final source = ScoreCourseCreditSource(score);

      final cached = await source.loadEarnedCourses();
      expect(fetches, 0);
      expect(cached?.map((course) => course.code), ['CS1001']);
      expect(cached?.single.name, '合成课程A');

      final refreshed = await source.loadEarnedCourses(refresh: true);
      expect(fetches, 1);
      expect(refreshed?.map((course) => course.code), ['CS1002']);

      final unavailable = ScoreController.forTesting(
        readCache: () async => null,
        saveCache: (_) async {},
        fetch: () async => throw StateError('成绩接口暂不可用'),
        bindingCheck: () async => true,
      );
      addTearDown(unavailable.dispose);
      expect(
        await ScoreCourseCreditSource(unavailable).loadEarnedCourses(),
        isNull,
      );
      final unbound = ScoreController.forTesting(
        readCache: () async => initial,
        saveCache: (_) async {},
        fetch: () async => initial,
        bindingCheck: () async => false,
      );
      addTearDown(unbound.dispose);
      expect(
        await ScoreCourseCreditSource(unbound).loadEarnedCourses(),
        isNull,
      );
    });

    test('AcademicPlanController 加载并刷新已获学分状态，绑定变化后清空旧状态', () async {
      final plan = AcademicPlan.fromApi(
        personal: const {'PYFADM': 'PLAN-1', 'PYFAMC': '合成培养方案'},
        detail: null,
        courses: const [
          {
            'KCM': '合成课程A',
            'KCH': 'A',
            'XF': '2',
            'XNXQ': '2025-2026-1',
            'XNXQ_DISPLAY': '2025-2026-1',
          },
        ],
        fetchedAt: DateTime.now(),
      );
      final refreshes = <bool>[];
      final controller = AcademicPlanController.forTesting(
        readCache: () async => plan,
        saveCache: (_) async {},
        fetch: () async => plan,
        bindingCheck: () async => true,
        loadEarnedCourses: (refresh) async {
          refreshes.add(refresh);
          return const [EarnedCourse(code: 'A', name: '合成课程A')];
        },
      );
      addTearDown(controller.dispose);

      await controller.ensureStarted();
      expect(refreshes, [false]);
      expect(controller.earnedCourses?.single.code, 'A');

      await controller.refresh();
      expect(refreshes, [false, true]);
      expect(controller.earnedCourses?.single.code, 'A');

      await controller.onPortalBindingChanged(false);
      expect(controller.earnedCourses, isNull);
    });

    test('AcademicPlanController 成绩源返回 null 或异常时清空状态，不保留旧状态', () async {
      final plan = AcademicPlan.fromApi(
        personal: const {'PYFADM': 'PLAN-1', 'PYFAMC': '合成培养方案'},
        detail: null,
        courses: const [
          {
            'KCM': '合成课程A',
            'KCH': 'A',
            'XF': '2',
            'XNXQ': '2025-2026-1',
            'XNXQ_DISPLAY': '2025-2026-1',
          },
        ],
        fetchedAt: DateTime.now(),
      );
      var mode = 'earned';
      final calls = <bool>[];
      final controller = AcademicPlanController.forTesting(
        readCache: () async => plan,
        saveCache: (_) async {},
        fetch: () async => plan,
        bindingCheck: () async => true,
        loadEarnedCourses: (refresh) async {
          calls.add(refresh);
          if (mode == 'throw') {
            throw StateError('synthetic credits unavailable');
          }
          if (mode == 'null') return null;
          return const [EarnedCourse(code: 'A', name: '合成课程A')];
        },
      );
      addTearDown(controller.dispose);

      await controller.ensureStarted();
      expect(controller.earnedCourses?.single.code, 'A');

      mode = 'null';
      await controller.refresh();
      expect(controller.earnedCourses, isNull);

      mode = 'earned';
      await controller.refresh();
      expect(controller.earnedCourses?.single.code, 'A');

      mode = 'throw';
      await controller.refresh();
      expect(controller.earnedCourses, isNull);
      expect(controller.plan, same(plan));
      expect(calls, [false, true, true, true]);
    });

    test('AcademicPlanController 缓存的学分加载未完成时手动刷新，会等待并补一次强制刷新', () async {
      final plan = AcademicPlan.fromApi(
        personal: const {'PYFADM': 'PLAN-1', 'PYFAMC': '合成培养方案'},
        detail: null,
        courses: const [
          {
            'KCM': '合成课程A',
            'KCH': 'A',
            'XF': '2',
            'XNXQ': '2025-2026-1',
            'XNXQ_DISPLAY': '2025-2026-1',
          },
        ],
        fetchedAt: DateTime.now(),
      );
      final first = Completer<List<EarnedCourse>?>();
      final started = Completer<void>();
      final calls = <bool>[];
      final controller = AcademicPlanController.forTesting(
        readCache: () async => plan,
        saveCache: (_) async {},
        fetch: () async => plan,
        bindingCheck: () async => true,
        loadEarnedCourses: (refresh) {
          calls.add(refresh);
          if (!refresh) {
            started.complete();
            return first.future;
          }
          return Future.value(const [EarnedCourse(code: 'B', name: '合成课程B')]);
        },
      );
      addTearDown(controller.dispose);

      final starting = controller.ensureStarted();
      await started.future;
      final refreshing = controller.refresh();
      await Future<void>.delayed(Duration.zero);
      expect(calls, [false]);
      first.complete(const [EarnedCourse(code: 'A', name: '合成课程A')]);
      await Future.wait([starting, refreshing]);
      expect(calls, [false, true]);
      expect(controller.earnedCourses?.single.code, 'B');
    });
  });

  group('专业排名本地快照', () {
    test('parseRankValue 只接受单个正整数名次', () {
      expect(parseRankValue('12'), 12);
      expect(parseRankValue(' 12名 '), 12);
      expect(parseRankValue('第 8 名'), 8);
      expect(parseRankValue('10 / 120'), 10);
      expect(parseRankValue('0'), isNull);
      expect(parseRankValue('--'), isNull);
      expect(parseRankValue('暂无'), isNull);
      expect(parseRankValue('3.5'), isNull);
      expect(parseRankValue(''), isNull);
    });

    test('同一学号同日只保留最新、跨日按日期升序、不同学号隔离、有上限', () {
      AcademicRankSnapshot snap(String date, String major, String cls) =>
          AcademicRankSnapshot(
            date: date,
            majorRank: major,
            classRank: cls,
            fetchedAt: DateTime.parse('${date}T10:00:00'),
          );
      var data = const AcademicRankHistoryData();
      expect(data.showTrend, isTrue);
      data = data.withSnapshot('202512340001', snap('2026-12-01', '10', '5'));
      data = data.withSnapshot('202512340001', snap('2026-12-02', '9', '4'));
      data = data.withSnapshot(
        '202512340001',
        snap('2026-12-01', '8 / 120', '3 / 30'),
      );
      expect(data.snapshotsFor('202512340001').map((s) => s.date), [
        '2026-12-01',
        '2026-12-02',
      ]);
      expect(data.snapshotsFor('202512340001').first.majorRank, '8 / 120');
      expect(data.snapshotsFor('202512340001').first.majorRankValue, 8);
      expect(data.snapshotsFor('202512340001').first.classRankValue, 3);

      data = data.withSnapshot('202512340099', snap('2026-12-02', '20', '6'));
      expect(data.snapshotsFor('202512340001'), hasLength(2));
      expect(data.snapshotsFor('202512340099').single.majorRank, '20');
      expect(data.snapshotsFor(''), isEmpty);

      var limited = const AcademicRankHistoryData();
      for (var i = 1; i <= 5; i++) {
        final day = '2026-11-${i.toString().padLeft(2, '0')}';
        limited = limited.withSnapshot(
          '202512340001',
          snap(day, '$i', '$i'),
          limit: 3,
        );
      }
      expect(limited.snapshotsFor('202512340001').map((s) => s.date), [
        '2026-11-03',
        '2026-11-04',
        '2026-11-05',
      ]);

      var many = const AcademicRankHistoryData();
      for (var i = 1; i <= maxAcademicRankStudents + 2; i++) {
        many = many.withSnapshot(
          '2025123400${i.toString().padLeft(2, '0')}',
          snap('2026-12-01', '1', '1'),
        );
      }
      expect(many.byStudent.length, maxAcademicRankStudents);
      expect(many.byStudent.containsKey('202512340001'), isFalse);
      expect(many.byStudent.containsKey('202512340007'), isTrue);
    });

    test('fromJson 容错损坏条目与旧格式，开关默认开启并往返持久化', () {
      final data = AcademicRankHistoryData.fromJson(const {
        'byStudent': {
          '202512340001': [
            {
              'date': '2026-12-01',
              'majorRank': '10',
              'classRank': '5',
              'fetchedAt': '2026-12-01T10:00:00',
            },
            {'date': 'bad'},
            'not-a-map',
            {
              'date': '2026-11-30',
              'majorRank': '12',
              'classRank': '6',
              'fetchedAt': '2026-11-30T10:00:00',
            },
          ],
          '': [
            {
              'date': '2026-12-01',
              'majorRank': '1',
              'classRank': '1',
              'fetchedAt': '2026-12-01T10:00:00',
            },
          ],
        },
      });
      expect(data.showTrend, isTrue);
      expect(data.snapshotsFor('202512340001').map((s) => s.date), [
        '2026-11-30',
        '2026-12-01',
      ]);
      expect(
        AcademicRankHistoryData.fromJson(const {'showTrend': false}).showTrend,
        isFalse,
      );
      expect(
        AcademicRankHistoryData.fromJson(const {'showTrend': 'no'}).showTrend,
        isTrue,
      );

      final off = data.withShowTrend(false);
      expect(off.showTrend, isFalse);
      final restored = AcademicRankHistoryData.fromJson(off.toJson());
      expect(restored.showTrend, isFalse);
      expect(restored.snapshotsFor('202512340001'), hasLength(2));

      final summary = AcademicSummary.fromJson(const {
        'XH': '202512340001',
        'ZYPM': '9 / 120',
        'BJPM': '4 / 30',
      }, fetchedAt: DateTime(2026, 12, 2));
      final snapshot = AcademicRankSnapshot.fromSummary(summary);
      expect(snapshot.date, '2026-12-02');
      expect(snapshot.majorRankValue, 9);
      expect(snapshot.classRankValue, 4);
    });

    test('AcademicController 刷新成功后写入本地快照，开关持久化且 debugReset 复原', () async {
      final saved = <AcademicRankHistoryData>[];
      final cachedHistory = AcademicRankHistoryData(
        byStudent: {
          '202512340001': [
            AcademicRankSnapshot(
              date: '2026-12-04',
              majorRank: '8 / 120',
              classRank: '4 / 30',
              fetchedAt: DateTime(2026, 12, 4, 9),
            ),
          ],
        },
      );
      final fetched = AcademicSummary.fromJson(const {
        'XH': '202512340001',
        'GPA': '3.9',
        'ZYPM': '6 / 120',
        'BJPM': '3 / 30',
      }, fetchedAt: DateTime(2026, 12, 5, 9));
      final controller = AcademicController.forTesting(
        readCache: () async => null,
        saveCache: (_) async {},
        fetch: () async => fetched,
        bindingCheck: () async => true,
        readRankHistory: () async => cachedHistory,
        saveRankHistory: (data) async => saved.add(data),
      );
      addTearDown(controller.dispose);

      await controller.ensureStarted();
      expect(controller.summary, same(fetched));
      expect(controller.rankSnapshots.map((s) => s.date), [
        '2026-12-04',
        '2026-12-05',
      ]);
      expect(controller.rankSnapshots.last.majorRankValue, 6);
      expect(saved, hasLength(1));
      expect(saved.last.showTrend, isTrue);

      await controller.setShowRankTrend(false);
      expect(controller.showRankTrend, isFalse);
      expect(saved, hasLength(2));
      expect(saved.last.showTrend, isFalse);
      expect(saved.last.snapshotsFor('202512340001'), hasLength(2));

      controller.debugReset();
      expect(controller.showRankTrend, isTrue);
      expect(controller.rankSnapshots, isEmpty);
      expect(controller.summary, isNull);
    });
  });

  group('劳动积分明细模型与接口', () {
    test('LaborScore.fromRows 解析活动明细与变动记录并保留旧缓存兼容', () {
      final fetchedAt = DateTime(2026, 12, 1);
      final score = LaborScore.fromRows(
        result: const [
          {'总积分': '16', '生活劳动': '6'},
        ],
        life: const [
          {'总积分': '7'},
        ],
        service: const [],
        major: const [],
        fetchedAt: fetchedAt,
        lifeActivities: const [
          LaborActivity(
            name: '合成活动',
            category: '生活劳动',
            score: '2',
            time: '2026-11-20',
            college: '合成学院',
          ),
        ],
        serviceActivities: const [],
        changeLog: const [
          LaborChangeLog(
            name: '生活劳动',
            before: '0',
            after: '2',
            time: '2026-11-20 10:00',
          ),
        ],
      );
      expect(score.liveLife, '7');
      expect(score.liveService, isNull);
      expect(score.liveMajor, isNull);
      expect(score.serviceActivities, isEmpty);
      expect(score.lifeActivities!.single.name, '合成活动');

      final restored = LaborScore.fromJson(
        score.toJson(),
        fetchedAt: fetchedAt,
      );
      expect(restored.lifeActivities!.single.score, '2');
      expect(restored.changeLog!.single.after, '2');
      expect(restored.serviceActivities, isEmpty);

      final legacy = Map<String, dynamic>.from(score.toJson())
        ..remove('lifeActivities')
        ..remove('serviceActivities')
        ..remove('changeLog');
      final old = LaborScore.fromJson(legacy, fetchedAt: fetchedAt);
      expect(old.lifeActivities, isNull);
      expect(old.serviceActivities, isNull);
      expect(old.changeLog, isNull);
      expect(old.official?.total, '16');
    });

    test('LaborActivity.fromRow 可见文本为空时用隐藏字段兜底，不保留学号姓名', () {
      final activity = LaborActivity.fromRow(
        const {
          '活动名称': '',
          '活动类别': '',
          '认定积分': '3',
          '活动时间': '2026-11-20',
          '所属学院': '',
        },
        hidden: const {
          'ActivityName': '合成活动',
          'ActivityCategory': '志愿服务',
          'XueYuanName': '合成学院',
          'StudentName': '测试',
          'StudentNumber': '202512340001',
        },
      );
      expect(activity.name, '合成活动');
      expect(activity.category, '志愿服务');
      expect(activity.college, '合成学院');
      expect(activity.toJson().values.join(), isNot(contains('202512340001')));
      expect(activity.toJson().values.join(), isNot(contains('测试')));

      final visible = LaborActivity.fromRow(
        const {
          '活动名称': '页面活动',
          '活动类别': '生活劳动',
          '认定积分': '1',
          '活动时间': 't',
          '所属学院': '学院',
        },
        hidden: const {'ActivityName': '隐藏活动'},
      );
      expect(visible.name, '页面活动');
      final log = LaborChangeLog.fromRow(const {
        '积分名称': '生活劳动',
        '更新前': '1',
        '更新后': '3',
        '更新时间': '2026-11-20 10:00',
        '姓名': '测试',
        '学号': '202512340001',
      });
      expect(log.toJson(), {
        'name': '生活劳动',
        'before': '1',
        'after': '3',
        'time': '2026-11-20 10:00',
      });
    });

    test('LaborScoreApi 沿页面链接抓取生活/服务明细与变动记录，缺失或 5xx 只降级该分项', () async {
      late _FakeExecutor executor;
      addTearDown(() => LaborScoreApi.debugExecutor = null);
      String summaryHtml({
        String logHref =
            '/ResultManage/StudentResult/ChangeLogList?UserID=mock&x=1&amp;y=2',
      }) =>
          '<table id="ResultManage_StudentResult_Index_table"><thead><tr>'
          '<th>生活劳动</th><th>服务劳动</th><th>专业劳动课程积分</th><th>竞赛积分</th><th>总积分</th><th>更新日期</th><th>操作</th>'
          '</tr></thead><tbody><tr>'
          '<td>6</td><td>4</td><td>2</td><td>2</td><td>14</td><td>2026-11-30</td>'
          '<td><a href="$logHref">变动</a></td>'
          '</tr></tbody></table>';
      String jifenHtml(String pc, String studentId) =>
          '<table id="c_app_page_index_StudentJiFen_table"><thead><tr><th>总积分</th><th>操作</th></tr></thead><tbody><tr>'
          '<td>${pc == '生活' ? 6 : 4}</td>'
          '<td><a href="JiFenDetail?StudentUserID=$studentId&amp;_pc=$pc">明细</a></td>'
          '</tr></tbody></table>';
      String detailHtml(List<String> names) =>
          '<table id="Activity_StudentJiFen_JiFenDetail_table"><thead><tr>'
          '<th>序号</th><th>活动名称</th><th>活动类别</th><th>认定积分</th><th>活动时间</th><th>所属学院</th><th>学号</th><th>姓名</th>'
          '</tr></thead><tbody>${names.map((name) => '<tr><td>1</td><td>$name</td><td>生活劳动</td><td>2</td><td>2026-11-20</td><td>合成学院</td><td>202512340001</td><td>测试</td></tr>').join()}</tbody></table>';
      const changeLogHtml =
          '<table id="ResultManage_StudentResult_Index_table"><thead><tr>'
          '<th>序号</th><th>积分名称</th><th>更新前</th><th>更新后</th><th>更新时间</th><th>姓名</th>'
          '</tr></thead><tbody><tr><td>1</td><td>生活劳动</td><td>4</td><td>6</td><td>2026-11-20 10:00</td><td>测试</td></tr></tbody></table>';

      final seen = <String>[];
      executor = _FakeExecutor((options) {
        final path = options.uri.path;
        seen.add(options.uri.toString());
        if (path == '/ResultManage/StudentResult') {
          return _htmlResponse(options, summaryHtml());
        }
        if (path == '/Activity/StudentJiFen/Index') {
          return _htmlResponse(
            options,
            jifenHtml(options.uri.queryParameters['pc'] ?? '', 'mock-user'),
          );
        }
        if (path == '/Activity/StudentJiFen/JiFenDetail') {
          final pc = options.uri.queryParameters['_pc'];
          return _htmlResponse(
            options,
            detailHtml(pc == '生活' ? ['合成生活活动'] : []),
          );
        }
        if (path == '/ResultManage/StudentResult/ChangeLogList') {
          return _htmlResponse(options, changeLogHtml);
        }
        if (path == '/ResultManage/ZYLDScoreHZ/Index4DefaultGrades') {
          return _htmlResponse(
            options,
            '<table id="ResultManage_ZYLDScoreHZ_Index_table"><thead><tr><th>专业劳动累计积分</th></tr></thead><tbody></tbody></table>',
          );
        }
        return _htmlResponse(options, '<html></html>');
      });
      LaborScoreApi.debugExecutor = executor;

      final score = await LaborScoreApi.fetch();
      expect(score.official?.total, '14');
      expect(score.liveLife, '6');
      expect(score.liveService, '4');
      expect(score.liveMajor, isNull);
      expect(score.lifeActivities!.single.name, '合成生活活动');
      expect(score.lifeActivities!.single.college, '合成学院');
      expect(score.serviceActivities, isEmpty);
      expect(score.changeLog!.single.name, '生活劳动');
      expect(score.changeLog!.single.before, '4');
      expect(
        seen.any((url) => url.contains('ChangeLogList?UserID=mock&x=1&y=2')),
        isTrue,
      );
      expect(
        seen.any(
          (url) => url.contains('JiFenDetail?StudentUserID=mock-user&_pc='),
        ),
        isTrue,
      );
      expect(seen.every((url) => url.startsWith('https://')), isTrue);

      // 生活明细返回 503，其余分项保留，生活明细降级为 null。
      LaborScoreApi.debugExecutor = _FakeExecutor((options) {
        final path = options.uri.path;
        if (path == '/ResultManage/StudentResult') {
          return _htmlResponse(options, summaryHtml());
        }
        if (path == '/Activity/StudentJiFen/Index') {
          final pc = options.uri.queryParameters['pc'] ?? '';
          return _htmlResponse(options, jifenHtml(pc, 'mock-user'));
        }
        if (path == '/Activity/StudentJiFen/JiFenDetail') {
          if (options.uri.queryParameters['_pc'] == '生活') {
            return Response<dynamic>(
              requestOptions: options,
              statusCode: 503,
              data: '合成维护',
            );
          }
          return _htmlResponse(options, detailHtml(const []));
        }
        if (path == '/ResultManage/StudentResult/ChangeLogList') {
          return _htmlResponse(options, changeLogHtml);
        }
        return _htmlResponse(
          options,
          '<table id="ResultManage_ZYLDScoreHZ_Index_table"><thead><tr><th>专业劳动累计积分</th></tr></thead><tbody></tbody></table>',
        );
      });
      final degraded = await LaborScoreApi.fetch();
      expect(degraded.official?.total, '14');
      expect(degraded.lifeActivities, isNull);
      expect(degraded.serviceActivities, isEmpty);
      expect(degraded.changeLog, hasLength(1));

      // 跨站链接不抓取，改动记录降级为 null；生活页没有明细链接也降级为 null。
      final crossSiteSeen = <String>[];
      LaborScoreApi.debugExecutor = _FakeExecutor((options) {
        crossSiteSeen.add(options.uri.toString());
        final path = options.uri.path;
        if (path == '/ResultManage/StudentResult') {
          return _htmlResponse(
            options,
            summaryHtml(
              logHref: 'https://other.campus.invalid/ResultManage/StudentResult/ChangeLogList?UserID=mock',
            ),
          );
        }
        if (path == '/Activity/StudentJiFen/Index') {
          return _htmlResponse(
            options,
            '<table id="c_app_page_index_StudentJiFen_table"><thead><tr><th>总积分</th></tr></thead><tbody><tr><td>4</td></tr></tbody></table>',
          );
        }
        return _htmlResponse(
          options,
          '<table id="ResultManage_ZYLDScoreHZ_Index_table"><thead><tr><th>专业劳动累计积分</th></tr></thead><tbody></tbody></table>',
        );
      });
      final noLinks = await LaborScoreApi.fetch();
      expect(noLinks.lifeActivities, isNull);
      expect(noLinks.serviceActivities, isNull);
      expect(noLinks.changeLog, isNull);
      expect(
        crossSiteSeen.any((url) => url.contains('other.campus.invalid')),
        isFalse,
      );
    });
  });

  group('一卡通数据解析与接口', () {
    test('金额、状态与卡片详情容错解析字符串数字并换算余额', () {
      expect(parseCampusCardFen('1,234.00'), 1234);
      expect(parseCampusCardFen(66), 66);
      expect(parseCampusCardFen(''), isNull);
      expect(parseCampusCardFlag('1'), isTrue);
      expect(parseCampusCardFlag(0), isFalse);
      expect(formatCampusCardMoney(1230), '¥12.30');
      expect(formatCampusCardMoney(-100), '-¥1.00');

      final cards = parseCampusCards(const {
        'card': [
          {
            'account': '202512',
            'cardname': '测试校园卡',
            'sno': '202512340001',
            'lostflag': 0,
            'freezeflag': '0',
          },
          {'account': '', 'cardname': '无效卡'},
        ],
      });
      expect(cards, hasLength(1));
      expect(cards.single.displayName, '测试校园卡');
      expect(cards.single.maskedAccount, '尾号 2512');
      expect(cards.single.isNormal, isTrue);

      final detail = CampusCardDetail.fromApi(const {
        'retcode': '0',
        'card': [
          {
            'account': '202512',
            'cardname': '测试校园卡',
            'lostflag': '1',
            'freezeflag': false,
            'db_balance': '1234',
            'unsettle_amount': 66,
            'accinfo': [
              {'name': '电子账户', 'type': '1', 'balance': '500'},
            ],
          },
        ],
      }, account: '202512');
      expect(detail.balanceFen, 1300);
      expect(detail.lost, isTrue);
      expect(detail.isNormal, isFalse);
      expect(detail.subAccounts.single.balanceFen, 500);
      expect(detail.subAccounts.single.displayName, '电子账户');

      expect(
        () => CampusCardDetail.fromApi(const {'card': []}, account: '202512'),
        throwsFormatException,
      );
      expect(
        () => CampusCardDetail.fromApi(const {
          'card': [
            {'account': '202512'},
          ],
        }, account: '202512'),
        throwsFormatException,
      );
    });

    test('流水分页解析、去重键与本月收支统计忽略其他月份和未知时间', () {
      final page = CampusTurnoverPage.fromApi(
        const {
          'records': [
            {
              'tranamt': 500,
              'typeFrom': '2',
              'type': '1',
              'resume': '食堂消费',
              'orderId': 'ord-1',
              'effectdateStr': '2026-12-01 12:30:00',
              'jndatetimeStr': '2026-12-01 12:00:00',
            },
            {
              'tranamt': '1000',
              'typeFrom': '1',
              'resume': '',
              'jndatetimeStr': '2026-12-15 08:00:00',
            },
            {
              'tranamt': '900',
              'typeFrom': '2',
              'resume': '上月消费',
              'jnditetimeStr': '2026-11-30 09:00:00',
            },
            {'tranamt': '20', 'typeFrom': '2', 'resume': '无时间记录'},
          ],
          'current': 1,
          'pages': 2,
          'total': 5,
        },
        requestedCurrent: 1,
        requestedSize: 20,
      );
      expect(page.records, hasLength(4));
      expect(page.hasMore, isTrue);
      expect(page.total, 5);
      expect(page.records[0].isExpense, isTrue);
      expect(page.records[0].signedAmountText, '-¥5.00');
      expect(page.records[0].dateLabel, '2026-12-01');
      expect(page.records[0].clockLabel, '12:30');
      expect(page.records[0].dedupeKey, 'id:ord-1');
      expect(page.records[1].isIncome, isTrue);
      expect(page.records[1].title, '充值');
      expect(page.records[1].signedAmountText, '+¥10.00');
      expect(page.records[3].dateLabel, '未知日期');

      final stats = CampusMonthStats.fromRecords(
        page.records,
        now: DateTime(2026, 12, 15),
      );
      expect(stats.spentFen, 500);
      expect(stats.incomeFen, 1000);
      expect(stats.expenseCount, 1);
      expect(stats.incomeCount, 1);
      expect(stats.count, 2);
      expect(stats.netFen, 500);

      expect(
        () => CampusTurnoverPage.fromApi(
          const {'records': 'bad'},
          requestedCurrent: 1,
          requestedSize: 20,
        ),
        throwsFormatException,
      );
      final empty = CampusTurnoverPage.fromApi(
        const {'records': [], 'current': 1, 'pages': 0, 'total': 0},
        requestedCurrent: 1,
        requestedSize: 20,
      );
      expect(empty.hasMore, isFalse);
    });

    test('CampusCardApi 走一卡通鉴权、处理 BOM 与业务错误', () async {
      final seen = <(String, Map<String, String>)>[];
      var mode = 'ok';
      addTearDown(() => CampusCardApi.debugExecutor = null);
      CampusCardApi.debugExecutor = _FakeExecutor((options) {
        seen.add((
          options.uri.path,
          Map<String, String>.from(options.uri.queryParameters),
        ));
        switch (options.uri.path) {
          case '/berserker-app/ykt/tsm/getCampusCards':
            if (mode == 'bad-json') {
              return _jsonResponse(options, 'not-json');
            }
            if (mode == 'rejected') {
              return _jsonResponse(options, {
                'code': 401,
                'message': '缺失令牌,鉴权失败',
              });
            }
            return _jsonResponse(
              options,
              '\uFEFF{"code":200,"data":{"card":[{"account":"202512","cardname":"测试校园卡","lostflag":"0","freezeflag":"0"}]}}',
            );
          case '/berserker-app/ykt/tsm/queryCard':
            if (mode == 'retcode') {
              return _jsonResponse(options, {
                'code': 200,
                'data': {'retcode': '1', 'errmsg': '卡片服务繁忙'},
              });
            }
            return _jsonResponse(options, {
              'code': 200,
              'data': {
                'retcode': '0',
                'card': [
                  {
                    'account': '202512',
                    'cardname': '测试校园卡',
                    'db_balance': '1234',
                    'unsettle_amount': '66',
                  },
                ],
              },
            });
          case '/berserker-search/search/personal/turnover':
            return _jsonResponse(options, {
              'code': 200,
              'data': {
                'records': [
                  {
                    'tranamt': '500',
                    'typeFrom': '2',
                    'resume': '食堂消费',
                    'orderId': 'ord-1',
                    'effectdateStr': '2026-12-01 12:30:00',
                  },
                ],
                'current': 1,
                'pages': 1,
                'total': 1,
              },
            });
        }
        throw StateError('未定义路径 ${options.uri.path}');
      });

      final cards = await CampusCardApi.fetchCards();
      expect(cards.single.account, '202512');
      final detail = await CampusCardApi.fetchCardDetail(
        '202512',
        fallback: cards.single,
      );
      expect(detail.balanceFen, 1300);
      final page = await CampusCardApi.fetchTurnover(
        account: '202512',
        current: 1,
        size: 20,
      );
      expect(page.records.single.summary, '食堂消费');
      expect(seen[1].$2, {'account': '202512'});
      expect(seen[2].$2, {
        'size': '20',
        'current': '1',
        'account': '202512',
        'type': '2',
      });

      mode = 'retcode';
      await expectLater(
        CampusCardApi.fetchCardDetail('202512'),
        throwsA(
          isA<DiagnosticException>()
              .having(
                (error) => error.code,
                'code',
                'campus_card_query_rejected',
              )
              .having((error) => error.message, 'message', contains('卡片服务繁忙')),
        ),
      );

      mode = 'bad-json';
      await expectLater(
        CampusCardApi.fetchCards(),
        throwsA(
          isA<DiagnosticException>().having(
            (error) => error.code,
            'code',
            'icard_json_invalid',
          ),
        ),
      );

      mode = 'rejected';
      await expectLater(
        CampusCardApi.fetchCards(),
        throwsA(
          isA<DiagnosticException>().having(
            (error) => error.code,
            'code',
            'icard_response_rejected',
          ),
        ),
      );
    });
  });
}

Response<dynamic> _jsonResponse(RequestOptions options, Object body) =>
    Response<dynamic>(
      requestOptions: options,
      statusCode: 200,
      data: body is String ? body : _jsonEncode(body),
    );

Response<dynamic> _htmlResponse(RequestOptions options, String body) =>
    Response<dynamic>(requestOptions: options, statusCode: 200, data: body);

String _jsonEncode(Object value) {
  // 避免在测试顶部额外引入 dart:convert 命名冲突。
  return const JsonEncoder().convert(value);
}

class _FakeExecutor extends SessionExecutor {
  _FakeExecutor(this.handler)
    : super(transport: CampusTransport.stateless(dio: Dio()));

  final Response<dynamic> Function(RequestOptions options) handler;

  @override
  Future<Response<dynamic>> execute<S>(
    ServiceAuthSpec<S> spec,
    RequestBuilder buildRequest, {
    bool idempotent = true,
  }) async => handler(buildRequest());
}
