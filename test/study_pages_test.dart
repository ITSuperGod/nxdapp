import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:xingli/core/academic/course_credits.dart';
import 'package:xingli/core/app_manifest.dart';
import 'package:xingli/core/app_registry.dart';
import 'package:xingli/core/app_select.dart';
import 'package:xingli/core/auth/portal_exceptions.dart';
import 'package:xingli/core/navigation/app_navigation.dart';
import 'package:xingli/core/theme.dart';
import 'package:xingli/mini_apps/academic/academic_controller.dart';
import 'package:xingli/mini_apps/academic/academic_models.dart';
import 'package:xingli/mini_apps/academic/academic_rank_history.dart';
import 'package:xingli/mini_apps/academic/academic_summary_card.dart';
import 'package:xingli/mini_apps/academic_plan/academic_plan_controller.dart';
import 'package:xingli/mini_apps/academic_plan/academic_plan_models.dart';
import 'package:xingli/mini_apps/academic_plan/academic_plan_page.dart';
import 'package:xingli/mini_apps/campus_card/campus_card_controller.dart';
import 'package:xingli/mini_apps/campus_card/campus_card_models.dart';
import 'package:xingli/mini_apps/campus_card/campus_card_page.dart';
import 'package:xingli/mini_apps/credit_categories/credit_categories_controller.dart';
import 'package:xingli/mini_apps/credit_categories/credit_categories_models.dart';
import 'package:xingli/mini_apps/credit_categories/credit_categories_page.dart';
import 'package:xingli/mini_apps/free_classroom/free_classroom_controller.dart';
import 'package:xingli/mini_apps/free_classroom/free_classroom_models.dart';
import 'package:xingli/mini_apps/free_classroom/free_classroom_page.dart';
import 'package:xingli/mini_apps/free_classroom/free_classroom_sheets.dart';
import 'package:xingli/mini_apps/innovation_credit/innovation_credit_card.dart';
import 'package:xingli/mini_apps/innovation_credit/innovation_credit_controller.dart';
import 'package:xingli/mini_apps/innovation_credit/innovation_credit_models.dart';
import 'package:xingli/mini_apps/innovation_credit/innovation_credit_page.dart';
import 'package:xingli/mini_apps/labor_score/labor_score_card.dart';
import 'package:xingli/mini_apps/labor_score/labor_score_controller.dart';
import 'package:xingli/mini_apps/labor_score/labor_score_models.dart';
import 'package:xingli/mini_apps/labor_score/labor_score_page.dart';
import 'package:xingli/mini_apps/score/score_card.dart';
import 'package:xingli/mini_apps/score/score_controller.dart';
import 'package:xingli/mini_apps/score/score_models.dart';
import 'package:xingli/mini_apps/score/score_page.dart';
import 'package:xingli/mini_apps/student_info/student_info_card.dart';
import 'package:xingli/mini_apps/student_info/student_info_controller.dart';
import 'package:xingli/mini_apps/student_info/student_info_models.dart';
import 'package:xingli/router.dart';
import 'package:xingli/shell/deferred_while_hidden.dart';

void main() {
  group('工具箱懒加载与状态恢复', () {
    testWidgets('根壳键盘与无障碍更新透传隐藏分支，切到双栏保留输入', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 900);
      addTearDown(tester.view.reset);
      final observed = <String, MediaQueryData>{};
      Widget probe() => Builder(
        builder: (context) {
          observed['toolbox'] = MediaQuery.of(context);
          return const Column(
            children: [
              TextField(key: Key('pane-input')),
              Text('工具箱配置探针'),
            ],
          );
        },
      );
      final navigation = AppNavigationController();
      final router = buildRouter(
        navigation: navigation,
        ignorePlatformInitialRoute: true,
        registry: AppRegistry([
          AppManifest(
            id: 'pane-probe',
            label: '面板测试',
            color: Colors.blue,
            showInHomeGrid: false,
            entry: (_) => const SizedBox.shrink(),
            studyCard: StudyCardContribution(builder: (_) => probe(), order: 0),
          ),
        ]),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        navigation.dispose();
        router.dispose();
      });
      await tester.pumpWidget(
        MaterialApp.router(
          theme: appLightTheme(),
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(1.5),
              accessibleNavigation: true,
              disableAnimations: true,
            ),
            child: child!,
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.tap(find.text('学习'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('pane-input')), '保留输入');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      // Scaffold 会消耗键盘边距；在真实分支导航器处验证面板收到完整配置。
      expect(
        MediaQuery.viewInsetsOf(
          navigation.branchNavigatorKeys[0].currentContext!,
        ).bottom,
        greaterThan(0),
      );
      expect(
        MediaQuery.viewInsetsOf(
          navigation.branchNavigatorKeys[2].currentContext!,
        ).bottom,
        greaterThan(0),
      );
      expect(observed['toolbox']!.accessibleNavigation, isTrue);
      expect(observed['toolbox']!.disableAnimations, isTrue);
      expect(observed['toolbox']!.textScaler.scale(10), 15);
      tester.view.physicalSize = const Size(800, 900);
      await tester.pumpAndSettle();
      expect(find.text('工具箱配置探针'), findsOneWidget);
      expect(find.text('保留输入'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('窄屏冷启动停留在首页仅预挂载学习缓存且 0 次远端请求，切到工具箱页签后触发 5 路刷新', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 1800);
      addTearDown(tester.view.reset);

      final fixture = _StudyFixture();
      final navigation = AppNavigationController();
      final router = buildRouter(
        navigation: navigation,
        registry: fixture.registry,
        ignorePlatformInitialRoute: true,
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        navigation.dispose();
        router.dispose();
        fixture.dispose();
      });

      await tester.pumpWidget(
        MaterialApp.router(theme: appLightTheme(), routerConfig: router),
      );
      await tester.pump();
      expect(fixture.totalReads, 0);
      expect(fixture.totalFetches, 0);

      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      expect(fixture.reads, isEmpty);
      expect(fixture.totalFetches, 0);

      await tester.tap(find.text('学习'));
      await tester.pumpAndSettle();

      expect(fixture.reads, {
        'student-info': 1,
        'academic': 1,
        'scores': 1,
        'innovation-credit': 1,
        'labor-score': 1,
      });
      expect(fixture.fetches, {
        'student-info': 1,
        'academic': 1,
        'scores': 1,
        'innovation-credit': 1,
        'labor-score': 1,
      });
      for (final text in _StudyFixture.freshTexts) {
        expect(find.text(text), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('无缓存卡片切到可见后失败可重试恢复，DeferredWhileHidden 与零数据进度状态正确', (
      tester,
    ) async {
      var fetches = 0;
      var failFirst = true;
      final fresh = AcademicSummary.fromJson({
        'XH': '202512340001',
        'GPA': '3.880',
        'PJJD': '4.120',
        'PJF': '91.5',
      }, fetchedAt: DateTime.now());
      final controller = AcademicController.forTesting(
        readCache: () async => null,
        saveCache: (_) async {},
        fetch: () async {
          fetches++;
          if (failFirst) {
            failFirst = false;
            throw const PortalCredentialError('登录凭据已失效');
          }
          return fresh;
        },
        bindingCheck: () async => true,
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: TickerMode(
            enabled: false,
            child: Scaffold(body: AcademicSummaryCard(controller: controller)),
          ),
        ),
      );
      await tester.pump();
      expect(fetches, 0);

      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: TickerMode(
            enabled: true,
            child: Scaffold(body: AcademicSummaryCard(controller: controller)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(fetches, 1);
      expect(find.text('登录凭据已失效'), findsOneWidget);

      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(fetches, 2);
      expect(find.text('3.880'), findsOneWidget);

      var builds = 0;
      Widget deferredHost({required bool visible}) => Directionality(
        textDirection: TextDirection.ltr,
        child: TickerMode(
          enabled: visible,
          child: DeferredWhileHidden(
            delay: const Duration(seconds: 1),
            builder: (_) {
              builds++;
              return const Text('延迟卡片');
            },
          ),
        ),
      );
      await tester.pumpWidget(deferredHost(visible: false));
      expect(builds, 0);
      await tester.pump(const Duration(milliseconds: 900));
      expect(builds, 0);
      await tester.pump(const Duration(milliseconds: 200));
      expect(builds, 1);
      await tester.pumpWidget(deferredHost(visible: false));
      expect(find.text('延迟卡片', skipOffstage: false), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());

      final empty = AcademicSummary.fromJson({
        'XH': '202512340001',
      }, fetchedAt: DateTime(2025, 9, 1));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AcademicSummaryBody(summary: empty)),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        0,
      );
      expect(find.text('已获 -- / 应修 --　0%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('成绩与双创页面', () {
    testWidgets('深色模式下无课程缓存仍可从工具箱查体测并返回', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final score = ScoreController.forTesting(
        readCache: () async => null,
        saveCache: (_) async {},
        fetch: () async => throw StateError('合成课程查询失败'),
        bindingCheck: () async => true,
      );
      final navigation = AppNavigationController();
      final router = buildRouter(
        navigation: navigation,
        registry: AppRegistry([
          AppManifest(
            id: 'scores',
            label: '成绩查询',
            color: kScoreColor,
            entry: (_) => ScorePage(controller: score),
            showInHomeGrid: false,
            studyCard: StudyCardContribution(
              builder: (_) => ScoreCard(controller: score),
              order: 30,
            ),
          ),
        ]),
        ignorePlatformInitialRoute: true,
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        router.dispose();
        navigation.dispose();
        score.dispose();
      });
      await tester.pumpWidget(
        MaterialApp.router(theme: appDarkTheme(), routerConfig: router),
      );
      await tester.tap(find.text('学习'));
      await tester.pumpAndSettle();
      expect(score.report, isNull);
      expect(score.portalBound, isTrue);
      await tester.tap(find.widgetWithText(ScoreCard, '成绩查询'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(AppSelectField<Object>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('体测成绩'));
      await tester.pumpAndSettle();
      expect(find.text('暂无体测成绩'), findsOneWidget);
      expect(find.text('成绩概览'), findsNothing);
      final context = tester.element(find.byType(ScorePage));
      expect(Theme.of(context).brightness, Brightness.dark);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ScorePage), findsNothing);
      expect(find.byType(ScoreCard).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('从历史课程切换到体测时展示最近学期概览并逐批显示成绩', (tester) async {
      final score = _scoreController(
        ScoreReport(
          records: [
            ScoreRecord.fromRow({
              'XNXQDM_DISPLAY': '2026-2027-1学期',
              'KCM': '当期课程',
              'ZCJ': '86',
              'XF': '3',
            }),
            ScoreRecord.fromRow({
              'XNXQDM_DISPLAY': '2025-2026-2学期',
              'KCM': '历史课程',
              'ZCJ': '49',
              'XF': '1',
            }),
          ],
          fetchedAt: DateTime.now(),
        ),
        batches: FitnessScoreBatch.fromRows([
          {'PC': '2025年2025级第一次体测成绩', 'ZCJ': 60},
          {'PC': '2026年2025级第二次体测成绩', 'ZCJ': 59.9},
        ]),
      );
      addTearDown(score.dispose);
      await _pumpNarrowPage(tester, ScorePage(controller: score));
      final picker = find.byType(AppSelectField<Object>);

      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('2025-2026-2学期'));
      await tester.pumpAndSettle();
      expect(find.text('49.0'), findsOneWidget);

      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('体测成绩'));
      await tester.pumpAndSettle();

      expect(find.text('成绩概览'), findsOneWidget);
      expect(find.text('2026-2027-1学期'), findsOneWidget);
      expect(find.text('86.0'), findsOneWidget);
      expect(find.text('49.0'), findsNothing);
      expect(find.text('2025级第一次体测'), findsOneWidget);
      expect(find.text('2025级第二次体测'), findsOneWidget);

      final semantics = tester.ensureSemantics();
      try {
        await tester.pump();
        expect(tester.getSemantics(find.text('60')).label, contains('60，及格'));
        expect(
          tester.getSemantics(find.text('59.9')).label,
          contains('59.9，未及格'),
        );
      } finally {
        semantics.dispose();
      }
    });

    testWidgets('窄屏初始态布局与成绩/双创空记录卡片正确渲染', (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(theme: appLightTheme(), home: const ScorePage()),
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, '成绩查询'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              const {'未绑定统一门户', '暂无成绩数据', '正在获取成绩…'}.contains(widget.data),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      final score = _scoreController(
        ScoreReport(records: const [], fetchedAt: DateTime.now()),
      );
      final innovation = _innovationController(
        InnovationCredit(
          total: '0',
          grade: '',
          items: const [],
          fetchedAt: DateTime.now(),
        ),
      );
      addTearDown(score.dispose);
      addTearDown(innovation.dispose);

      await _pumpNarrowPage(tester, ScorePage(controller: score));
      expect(find.text('这个学期还没有成绩记录'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await _pumpNarrowPage(
        tester,
        InnovationCreditPage(controller: innovation),
      );
      expect(find.text('暂无已认定的双创学分'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('200 门成绩与 200 项双创学分按可视范围懒加载并可滚动至末行', (tester) async {
      final report = ScoreReport(
        records: [
          for (var index = 0; index < 200; index++)
            ScoreRecord.fromJson({
              'term': '2026-2027-1',
              'courseName': '测试课程 $index',
              'score': '80',
              'credit': '1',
            }),
        ],
        fetchedAt: DateTime.now(),
      );
      final scoreController = _scoreController(report);
      addTearDown(scoreController.dispose);
      await _pumpNarrowPage(tester, ScorePage(controller: scoreController));
      expect(find.text('200 门'), findsNWidgets(2));
      await _expectLazyRows(tester, '测试课程');
      expect(tester.takeException(), isNull);

      final credit = InnovationCredit(
        total: '200',
        grade: '合格',
        items: [
          for (var index = 0; index < 200; index++)
            InnovationCreditItem.fromJson({
              'name': '测试项目 $index',
              'score': '1',
              'date': '2026-10-01',
              'status': '审核通过',
            }),
        ],
        fetchedAt: DateTime.now(),
      );
      final innovationController = _innovationController(credit);
      addTearDown(innovationController.dispose);
      await _pumpNarrowPage(
        tester,
        InnovationCreditPage(controller: innovationController),
      );
      await _expectLazyRows(tester, '测试项目');
      expect(tester.takeException(), isNull);
    });
  });

  group('空教室页面与筛选交互', () {
    testWidgets('360 宽布局、吸顶滚动、时段点击、分区筛选与单选面板交互无溢出', (tester) async {
      const options = [
        SheetOption<String>(value: null, label: '全部教室'),
        SheetOption<String>(value: '实验室', label: '实验室', hint: '3 间'),
      ];
      SheetOption<String>? picked;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  picked = await showOptionSheet<String>(
                    context,
                    title: '房间类型',
                    options: options,
                    current: '实验室',
                  );
                },
                child: const Text('选择类型'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('选择类型'));
      await tester.pumpAndSettle();
      expect(find.text('3 间'), findsOneWidget);
      await tester.tap(find.text('全部教室'));
      await tester.pumpAndSettle();
      expect(picked, same(options.first));

      await tester.tap(find.text('选择类型'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(picked, isNull);
      expect(tester.takeException(), isNull);

      await _pumpFreeClassroomPage(tester);
      expect(tester.takeException(), isNull);

      expect(find.text('文德楼'), findsOneWidget);
      expect(find.text('今天'), findsOneWidget);
      for (final label in ['1-2', '3-4', '5-6', '7-8', '9-11']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('所选时段全部空闲'), findsOneWidget);
      expect(find.text('文德S401'), findsNothing);
      expect(find.textContaining('间可用'), findsOneWidget);

      expect(find.text('N 区'), findsOneWidget);
      expect(find.text('C 区'), findsOneWidget);
      expect(find.text('S 区'), findsOneWidget);
      await tester.tap(find.text('C 区'));
      await tester.pumpAndSettle();
      expect(find.text('文德C104'), findsOneWidget);
      expect(find.text('文德N201'), findsNothing);
      expect(find.text('文德N101A'), findsNothing);

      await tester.tap(find.text('C 区'));
      await tester.pumpAndSettle();
      final list = find.byType(CustomScrollView);
      await tester.drag(list, const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('间可用'), findsOneWidget);
      expect(find.text('1-2').hitTestable(), findsOneWidget);

      await tester.tap(find.text('1-2'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('全占用的教室默认折叠在最底部，点段标题可展开与收起', (tester) async {
      await _pumpFreeClassroomPage(tester);
      final list = find.byType(CustomScrollView);
      await tester.drag(list, const Offset(0, -2000));
      await tester.pumpAndSettle();
      final busyHeader = find.text('所选时段全部占用');
      expect(busyHeader, findsOneWidget);
      expect(find.text('文德N203'), findsNothing);

      await tester.tap(busyHeader);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.drag(list, const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.text('文德N203'), findsOneWidget);

      await tester.drag(list, const Offset(0, 4000));
      await tester.pumpAndSettle();
      await tester.tap(find.text('所选时段全部空闲'));
      await tester.pumpAndSettle();
      expect(find.text('文德N201'), findsNothing);
    });
  });

  group('学习页新增页面与专业排名趋势', () {
    void useTallSurface(WidgetTester tester) {
      tester.view.physicalSize = const Size(500, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    testWidgets('学分分类页：未绑定引导，失败重试后可查看分类并展开收起与刷新', (tester) async {
      useTallSurface(tester);
      final unbound = CreditCategoriesController.forTesting(
        readCache: () async => null,
        saveCache: (_) async {},
        fetch: () async => throw StateError('未绑定不应发请求'),
        bindingCheck: () async => false,
      );
      addTearDown(unbound.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: CreditCategoriesPage(controller: unbound),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('未绑定统一门户'), findsOneWidget);
      expect(unbound.overview, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      final overview = CreditCategoriesOverview.fromApi(
        planInfo: const {'PYFADM': 'PLAN-1', 'PYFAMC': '2025级合成专业培养方案（普通班）'},
        datas: const {
          'calculatedTime': '2026-12-01',
          'fanbx': {
            'id': 'root',
            'name': '毕业要求',
            'creditsRequired': 160,
            'creditsEarned': 50,
            'children': [
              {
                'id': 'c1',
                'name': '通识教育',
                'creditsRequired': 40,
                'creditsEarned': 45,
                'children': [
                  {
                    'id': 'c1-1',
                    'name': '思政课程',
                    'creditsRequired': 16,
                    'creditsEarned': 16,
                    'checkCourseVOS': [
                      {
                        'courseName': '合成课程A',
                        'credit': 3,
                        'passed': true,
                        'courseNature': '必修',
                        'schoolYearTerms': ['2025-2026-1'],
                      },
                    ],
                  },
                ],
              },
              {
                'id': 'c2',
                'name': '专业教育',
                'creditsRequired': 60,
                'creditsEarned': 20,
              },
            ],
          },
        },
        fetchedAt: DateTime.now(),
      );
      var fetches = 0;
      var failFirst = true;
      final controller = CreditCategoriesController.forTesting(
        readCache: () async => null,
        saveCache: (_) async {},
        fetch: () async {
          fetches++;
          if (failFirst) {
            failFirst = false;
            throw const PortalCredentialError('登录凭据已失效');
          }
          return overview;
        },
        bindingCheck: () async => true,
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: CreditCategoriesPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      expect(fetches, 1);
      expect(find.text('登录凭据已失效'), findsOneWidget);

      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(fetches, 2);
      expect(find.text('2025级合成专业培养方案（普通班）'), findsOneWidget);
      expect(find.text('毕业要求 160 学分'), findsOneWidget);
      expect(find.text('50 学分已获'), findsOneWidget);
      expect(find.textContaining('还差 110 学分'), findsOneWidget);
      expect(find.text('思政课程'), findsNothing);
      expect(find.text('合成课程A'), findsNothing);

      await tester.tap(find.text('通识教育'));
      await tester.pumpAndSettle();
      expect(find.text('思政课程'), findsOneWidget);
      expect(find.text('合成课程A'), findsNothing);

      await tester.tap(find.text('思政课程'));
      await tester.pumpAndSettle();
      expect(find.text('合成课程A'), findsOneWidget);
      expect(find.text('3 学分'), findsOneWidget);
      expect(find.textContaining('已通过'), findsOneWidget);

      await tester.tap(find.text('思政课程'));
      await tester.pumpAndSettle();
      expect(find.text('合成课程A'), findsNothing);

      await tester.tap(find.byTooltip('刷新学分分类'));
      await tester.pumpAndSettle();
      expect(fetches, 3);
      expect(find.textContaining('仅供参考，以毕业审查结果为准'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('培养计划页：未绑定引导，失败重试后展示完整方案与学期摘要，学期默认折叠并可展开收起与刷新', (tester) async {
      useTallSurface(tester);
      final unbound = AcademicPlanController.forTesting(
        readCache: () async => null,
        saveCache: (_) async {},
        fetch: () async => throw StateError('未绑定不应发请求'),
        bindingCheck: () async => false,
      );
      addTearDown(unbound.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: AcademicPlanPage(controller: unbound),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('未绑定统一门户'), findsOneWidget);
      expect(unbound.plan, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      final plan = AcademicPlan.fromApi(
        personal: const {
          'PYFADM': 'PLAN-1',
          'PYFAMC': '2025级合成专业本科培养方案（普通班）',
          'ZYDM_DISPLAY': '合成专业',
          'XZNJ_DISPLAY': '2025',
          'XDLXDM_DISPLAY': '普通本科',
          'YXDM_DISPLAY': '合成学院',
          'ZSYQXF': 165,
          'YWCXF': 30.5,
        },
        detail: const {'XZNX': 4, 'DWDM_DISPLAY': '合成学院'},
        courses: const [
          {
            'KCM': '合成课程A',
            'XF': '3.5',
            'XNXQ': '2025-2026-1',
            'XNXQ_DISPLAY': '2025-2026-1',
            'XDXQ': '1',
            'PX': '1',
            'KCXZDM_DISPLAY': '必修',
            'KZM': '专业必修',
            'SFZGKC': '是',
          },
          {
            'KCM': '合成课程B',
            'XF': '2',
            'XNXQ': '2025-2026-2',
            'XNXQ_DISPLAY': '2025-2026-2',
            'XDXQ': '2',
            'PX': '2',
            'KCXZDM_DISPLAY': '选修',
          },
        ],
        fetchedAt: DateTime.now(),
      );
      var fetches = 0;
      var failFirst = true;
      final controller = AcademicPlanController.forTesting(
        readCache: () async => null,
        saveCache: (_) async {},
        fetch: () async {
          fetches++;
          if (failFirst) {
            failFirst = false;
            throw const PortalCredentialError('登录凭据已失效');
          }
          return plan;
        },
        bindingCheck: () async => true,
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: AcademicPlanPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      expect(fetches, 1);
      expect(find.text('登录凭据已失效'), findsOneWidget);

      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(fetches, 2);
      expect(find.text('2025级合成专业本科培养方案（普通班）'), findsOneWidget);
      expect(find.text('合成专业 · 2025 · 普通本科'), findsOneWidget);
      expect(find.text('165 学分'), findsOneWidget);
      expect(find.text('30.50 学分'), findsOneWidget);
      expect(find.text('2 门 · 2 个学期'), findsOneWidget);
      expect(find.text('2025-2026-1'), findsOneWidget);
      expect(find.text('1 门课程 · 3.50 学分'), findsOneWidget);
      expect(find.text('合成课程A'), findsNothing);

      await tester.tap(find.text('2025-2026-1'));
      await tester.pumpAndSettle();
      expect(find.text('合成课程A'), findsOneWidget);
      expect(find.text('3.50 学分'), findsOneWidget);
      expect(find.text('必修 · 专业必修'), findsOneWidget);
      expect(find.text('主干'), findsOneWidget);
      expect(find.text('合成课程B'), findsNothing);

      await tester.tap(find.text('2025-2026-1'));
      await tester.pumpAndSettle();
      expect(find.text('合成课程A'), findsNothing);

      await tester.tap(find.byTooltip('刷新培养计划'));
      await tester.pumpAndSettle();
      expect(fetches, 3);
      expect(find.textContaining('以教务系统最终审核为准'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('培养计划页：课程按已获学分显示状态，成绩不可用时保持中性', (tester) async {
      useTallSurface(tester);
      final plan = AcademicPlan.fromApi(
        personal: const {'PYFADM': 'PLAN-1', 'PYFAMC': '2025级合成专业本科培养方案'},
        detail: null,
        courses: const [
          {
            'KCM': '合成课程A',
            'KCH': 'A',
            'XF': '2',
            'XNXQ': '2025-2026-1',
            'XNXQ_DISPLAY': '2025-2026-1',
            'XDXQ': '1',
            'PX': '1',
          },
          {
            'KCM': '合成课程B',
            'KCH': 'B',
            'XF': '2',
            'XNXQ': '2025-2026-1',
            'XNXQ_DISPLAY': '2025-2026-1',
            'XDXQ': '1',
            'PX': '2',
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
          return [
            const EarnedCourse(code: 'A', name: '合成课程A'),
            if (refresh) const EarnedCourse(code: 'B', name: '合成课程B'),
          ];
        },
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: AcademicPlanPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('2025-2026-1'));
      await tester.pumpAndSettle();
      expect(find.text('合成课程A'), findsOneWidget);
      expect(find.text('合成课程B'), findsOneWidget);
      expect(find.text('已获学分'), findsOneWidget);
      expect(find.text('未获学分'), findsOneWidget);
      expect(refreshes, [false]);

      await tester.tap(find.byTooltip('刷新培养计划'));
      await tester.pumpAndSettle();
      expect(refreshes, [false, true]);
      expect(find.text('已获学分'), findsNWidgets(2));
      expect(find.text('未获学分'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      final unknown = AcademicPlanController.forTesting(
        readCache: () async => plan,
        saveCache: (_) async {},
        fetch: () async => plan,
        bindingCheck: () async => true,
        loadEarnedCourses: (_) async => null,
      );
      addTearDown(unknown.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: AcademicPlanPage(controller: unknown),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('2025-2026-1'));
      await tester.pumpAndSettle();
      expect(find.text('合成课程A'), findsOneWidget);
      expect(find.text('合成课程B'), findsOneWidget);
      expect(find.text('已获学分'), findsNothing);
      expect(find.text('未获学分'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('劳动积分页展示活动明细与积分变动记录，降级时提示刷新', (tester) async {
      useTallSurface(tester);
      final fetchedAt = DateTime.now();
      final base = _laborScore('96', '2026-11-20', fetchedAt);
      final withDetails = LaborScore(
        official: base.official,
        liveLife: '7',
        liveService: '4',
        liveMajor: null,
        fetchedAt: fetchedAt,
        lifeActivities: const [
          LaborActivity(
            name: '合成生活活动',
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
            before: '4',
            after: '6',
            time: '2026-11-20 10:00',
          ),
        ],
      );
      final controller = LaborScoreController.forTesting(
        readCache: () async => withDetails,
        saveCache: (_) async {},
        fetch: () async => withDetails,
        bindingCheck: () async => true,
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: LaborScorePage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('生活劳动明细'), findsOneWidget);
      expect(find.text('合成生活活动'), findsOneWidget);
      expect(find.text('+2'), findsOneWidget);
      expect(find.text('服务劳动明细'), findsOneWidget);
      expect(find.text('暂无服务劳动活动记录'), findsOneWidget);
      expect(find.text('积分变动记录'), findsOneWidget);
      expect(find.text('4 → 6'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());

      final degraded = LaborScore(
        official: base.official,
        liveLife: null,
        liveService: null,
        liveMajor: null,
        fetchedAt: fetchedAt,
      );
      final degradedController = LaborScoreController.forTesting(
        readCache: () async => degraded,
        saveCache: (_) async {},
        fetch: () async => degraded,
        bindingCheck: () async => true,
      );
      addTearDown(degradedController.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: LaborScorePage(controller: degradedController),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('活动明细暂时无法获取，请稍后刷新'), findsNWidgets(2));
      expect(find.text('积分变动记录暂时无法获取，请稍后刷新'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('排名趋势：无记录、单点不画折线，更新按钮触发刷新并记录快照', (tester) async {
      useTallSurface(tester);
      var fetches = 0;
      final saved = <AcademicRankHistoryData>[];
      final cached = _academicSummary('3.950', DateTime.now());
      final controller = AcademicController.forTesting(
        readCache: () async => cached,
        saveCache: (_) async {},
        fetch: () async {
          fetches++;
          return cached;
        },
        bindingCheck: () async => true,
        readRankHistory: () async => null,
        saveRankHistory: (data) async => saved.add(data),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_academicSummaryHost(controller));
      await tester.pumpAndSettle();
      expect(fetches, 0);
      expect(find.text('专业排名趋势'), findsOneWidget);
      expect(find.byType(LineChart), findsNothing);
      expect(find.text('暂无排名记录，每次更新学业概览后自动记录当天排名'), findsOneWidget);
      expect(find.text('专业排名 10 / 120 · 班级排名 5 / 30'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();
      expect(fetches, 1);
      expect(saved, hasLength(1));
      expect(controller.rankSnapshots, hasLength(1));
      expect(find.byType(LineChart), findsNothing);
      expect(find.textContaining('继续更新收集到至少两天的记录后显示趋势折线'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('排名趋势：仅有非数字排名记录时提示并保持不画折线', (tester) async {
      useTallSurface(tester);
      final cached = _academicSummary('3.950', DateTime.now());
      final controller = AcademicController.forTesting(
        readCache: () async => cached,
        saveCache: (_) async {},
        fetch: () async => cached,
        bindingCheck: () async => true,
        readRankHistory: () async => AcademicRankHistoryData(
          byStudent: {
            '202512340001': [_rankSnapshot('2026-12-01', '暂无')],
          },
        ),
        saveRankHistory: (_) async {},
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_academicSummaryHost(controller));
      await tester.pumpAndSettle();
      expect(find.byType(LineChart), findsNothing);
      expect(find.text('已有记录里的专业排名不是有效名次，暂不绘制趋势'), findsOneWidget);
    });

    testWidgets('排名趋势：至少两个有效点绘制折线并显示上升，开关隐藏恢复并持久化', (tester) async {
      useTallSurface(tester);
      final cached = _academicSummary('3.950', DateTime.now());
      final saved = <AcademicRankHistoryData>[];
      final controller = AcademicController.forTesting(
        readCache: () async => cached,
        saveCache: (_) async {},
        fetch: () async => cached,
        bindingCheck: () async => true,
        readRankHistory: () async => AcademicRankHistoryData(
          byStudent: {
            '202512340001': [
              _rankSnapshot('2026-11-30', '12 / 120'),
              _rankSnapshot('2026-12-01', '10 / 120'),
            ],
          },
        ),
        saveRankHistory: (data) async => saved.add(data),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(_academicSummaryHost(controller));
      await tester.pumpAndSettle();
      expect(find.byType(LineChart), findsOneWidget);
      expect(find.text('较上次上升 2 名'), findsOneWidget);
      expect(find.text('专业排名 10 / 120 · 班级排名 5 / 30'), findsOneWidget);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(controller.showRankTrend, isFalse);
      expect(saved, hasLength(1));
      expect(saved.single.showTrend, isFalse);
      expect(find.byType(LineChart), findsNothing);
      expect(find.text('专业排名趋势'), findsOneWidget);
      expect(find.textContaining('班级排名 5 / 30'), findsNothing);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(controller.showRankTrend, isTrue);
      expect(saved, hasLength(2));
      expect(saved.last.showTrend, isTrue);
      expect(find.byType(LineChart), findsOneWidget);
    });

    testWidgets('排名趋势：名次下降与持平显示对应变化文案', (tester) async {
      useTallSurface(tester);
      final cached = _academicSummary('3.950', DateTime.now());
      for (final (ranks, text) in [
        (['10 / 120', '12 / 120'], '较上次下降 2 名'),
        (['10 / 120', '10 / 120'], '与上次持平'),
      ]) {
        final controller = AcademicController.forTesting(
          readCache: () async => cached,
          saveCache: (_) async {},
          fetch: () async => cached,
          bindingCheck: () async => true,
          readRankHistory: () async => AcademicRankHistoryData(
            byStudent: {
              '202512340001': [
                _rankSnapshot('2026-11-30', ranks[0]),
                _rankSnapshot('2026-12-01', ranks[1]),
              ],
            },
          ),
          saveRankHistory: (_) async {},
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.pumpWidget(_academicSummaryHost(controller));
        await tester.pumpAndSettle();
        expect(find.text(text), findsOneWidget, reason: text);
        expect(find.byType(LineChart), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        controller.dispose();
      }
    });

    testWidgets('学业卡片快捷入口进入学分分类与培养计划页面', (tester) async {
      useTallSurface(tester);
      final summary = _academicSummary('3.950', DateTime.now());
      final controller = AcademicController.forTesting(
        readCache: () async => summary,
        saveCache: (_) async {},
        fetch: () async => summary,
        bindingCheck: () async => true,
      );
      final credit = CreditCategoriesController.forTesting(
        readCache: () async => null,
        saveCache: (_) async {},
        fetch: () async => throw StateError('未绑定不应发请求'),
        bindingCheck: () async => false,
      );
      final plan = AcademicPlanController.forTesting(
        readCache: () async => null,
        saveCache: (_) async {},
        fetch: () async => throw StateError('未绑定不应发请求'),
        bindingCheck: () async => false,
      );
      addTearDown(() {
        controller.dispose();
        credit.dispose();
        plan.dispose();
      });
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: AcademicSummaryCard(controller: controller),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/apps/:appId',
            builder: (_, state) {
              final id = state.pathParameters['appId'];
              return id == 'credit-categories'
                  ? CreditCategoriesPage(controller: credit)
                  : id == 'academic-plan'
                  ? AcademicPlanPage(controller: plan)
                  : const Scaffold(body: Text('未知入口'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(theme: appLightTheme(), routerConfig: router),
      );
      await tester.pumpAndSettle();
      expect(find.text('学分分类'), findsOneWidget);
      expect(find.text('培养计划'), findsOneWidget);

      await tester.tap(find.text('学分分类'));
      await tester.pumpAndSettle();
      expect(find.byType(CreditCategoriesPage), findsOneWidget);
      expect(find.text('未绑定统一门户'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('培养计划'));
      await tester.pumpAndSettle();
      expect(find.byType(AcademicPlanPage), findsOneWidget);
      expect(find.text('未绑定统一门户'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('一卡通页：未绑定引导，失败重试后展示余额与流水，可切卡、加载更多与刷新', (tester) async {
      useTallSurface(tester);
      final unbound = CampusCardController.forTesting(
        bindingCheck: () async => false,
        fetchCards: () async => throw StateError('未绑定不应发请求'),
        fetchDetail: (_) async => throw StateError('未绑定不应发请求'),
        fetchTurnover: (_, _, _) async => throw StateError('未绑定不应发请求'),
      );
      addTearDown(unbound.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: CampusCardPage(controller: unbound),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('未绑定统一门户'), findsOneWidget);
      expect(unbound.cards, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      CampusCard card(String account, String name) => CampusCard(
        account: account,
        cardName: name,
        lost: false,
        frozen: false,
      );
      CampusTurnoverRecord record(
        String orderId,
        int amount,
        String summary,
        String time, {
        String typeFrom = '2',
      }) => CampusTurnoverRecord.fromJson({
        'tranamt': amount,
        'typeFrom': typeFrom,
        'resume': summary,
        'orderId': orderId,
        'effectdateStr': time,
      });
      var failFirst = true;
      var cardFetches = 0;
      final detailAccounts = <String>[];
      final controller = CampusCardController.forTesting(
        bindingCheck: () async => true,
        fetchCards: () async {
          cardFetches++;
          if (failFirst) {
            failFirst = false;
            throw const PortalCredentialError('登录凭据已失效');
          }
          return [card('202512', '测试校园卡'), card('202513', '测试副卡')];
        },
        fetchDetail: (item) async {
          detailAccounts.add(item.account);
          return CampusCardDetail(
            account: item.account,
            cardName: item.cardName,
            lost: false,
            frozen: false,
            balanceFen: item.account == '202512' ? 1300 : 500,
            subAccounts: const [
              CampusSubAccount(name: '电子账户', type: '1', balanceFen: 500),
            ],
          );
        },
        fetchTurnover: (account, current, size) async {
          if (account == '202513') {
            return CampusTurnoverPage(
              records: [record('ord-9', 50, '副卡消费', '2026-12-12 09:00:00')],
              current: 1,
              pages: 1,
              total: 1,
            );
          }
          if (current == 1) {
            return CampusTurnoverPage(
              records: [
                record('ord-1', 500, '食堂消费', '2026-12-10 12:00:00'),
                record(
                  'ord-2',
                  1000,
                  '圈存充值',
                  '2026-12-11 08:00:00',
                  typeFrom: '1',
                ),
              ],
              current: 1,
              pages: 2,
              total: 3,
            );
          }
          return CampusTurnoverPage(
            records: [record('ord-3', 300, '超市消费', '2026-12-09 18:00:00')],
            current: 2,
            pages: 2,
            total: 3,
          );
        },
        now: () => DateTime(2026, 12, 15),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: CampusCardPage(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      expect(cardFetches, 1);
      expect(find.text('登录凭据已失效'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);

      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(cardFetches, 2);
      expect(find.text('测试校园卡'), findsOneWidget);
      expect(find.textContaining('¥13.00'), findsOneWidget);
      expect(find.textContaining('校园卡余额'), findsOneWidget);
      expect(find.text('正常'), findsOneWidget);
      expect(find.text('电子账户'), findsOneWidget);
      expect(find.text('本月收支'), findsOneWidget);
      expect(find.text('食堂消费'), findsOneWidget);
      expect(find.text('圈存充值'), findsOneWidget);
      expect(find.byKey(const Key('campus_card_load_more')), findsOneWidget);

      await tester.tap(find.byKey(const Key('campus_card_load_more')));
      await tester.pumpAndSettle();
      expect(find.text('超市消费'), findsOneWidget);
      expect(find.byKey(const Key('campus_card_load_more')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('campus_card_option_202513')));
      await tester.pumpAndSettle();
      expect(controller.selectedAccount, '202513');
      expect(controller.detail?.account, '202513');
      expect(find.text('副卡消费'), findsOneWidget);
      expect(find.text('食堂消费'), findsNothing);
      expect(detailAccounts, ['202512', '202513']);

      await tester.tap(find.byTooltip('刷新一卡通'));
      await tester.pumpAndSettle();
      expect(cardFetches, 3);
      expect(controller.selectedAccount, '202513');
      expect(find.text('副卡消费'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

ScoreController _scoreController(
  ScoreReport report, {
  List<FitnessScoreBatch>? batches,
}) => ScoreController.forTesting(
  readCache: () async => report,
  saveCache: (_) async {},
  fetch: () async => report,
  bindingCheck: () async => true,
  fetchFitness: batches == null ? null : () async => batches,
);

InnovationCreditController _innovationController(InnovationCredit credit) =>
    InnovationCreditController.forTesting(
      readCache: () async => credit,
      saveCache: (_) async {},
      fetch: () async => credit,
      bindingCheck: () async => true,
    );

Future<void> _pumpNarrowPage(WidgetTester tester, Widget page) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(MaterialApp(theme: appLightTheme(), home: page));
  await tester.pumpAndSettle();
}

Future<void> _expectLazyRows(WidgetTester tester, String prefix) async {
  expect(find.text('$prefix 0'), findsOneWidget);
  expect(find.text('$prefix 199', skipOffstage: false), findsNothing);
  expect(
    find
        .byWidgetPredicate(
          (widget) =>
              widget is Text && (widget.data?.startsWith(prefix) ?? false),
          skipOffstage: false,
        )
        .evaluate()
        .length,
    lessThan(30),
  );
  await tester.scrollUntilVisible(
    find.text('$prefix 199'),
    600,
    scrollable: find.byType(Scrollable),
    maxScrolls: 80,
  );
  await tester.pumpAndSettle();
  expect(find.text('$prefix 199').hitTestable(), findsOneWidget);
  expect(find.text('$prefix 0', skipOffstage: false), findsNothing);
}

Future<void> _pumpFreeClassroomPage(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox.shrink());
  final day = _fakeClassroomDay();
  final c = FreeClassroomController.instance;
  c.debugSetResult(
    day,
    buildings: [
      day.building,
      const Building(code: '1-202', name: '明德楼'),
    ],
  );
  c.setZone(null);
  c.setFloor(null);
  c.setType(null);
  c.setMinSeats(0);
  await tester.pumpWidget(const MaterialApp(home: FreeClassroomPage()));
  await tester.pumpAndSettle();
}

ClassroomDay _fakeClassroomDay() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  const building = Building(code: '1-120', name: '文德楼');
  final calendar = TermCalendar(
    termCode: '2026-2027-1',
    week: 4,
    weekday: today.weekday,
    groups: PeriodGroup.defaults,
  );
  Map<String, dynamic> row(
    String name,
    String type,
    int floor,
    int seats,
    List<String?> jc,
  ) => {
    'JASMC': name,
    'JASLXDM_DISPLAY': type,
    'LC': floor,
    'SKZWS': seats,
    for (var i = 0; i < jc.length; i++) 'JC${i + 1}': jc[i],
  };
  const free = <String?>[
    null,
    null,
    null,
    null,
    null,
    null,
    null,
    null,
    null,
    null,
    null,
  ];
  final rows = <Map<String, dynamic>>[
    row('文德N101A', '多媒体教室', 1, 180, [
      '0_01',
      '0_01',
      '0_01',
      '0_01',
      '1_01',
      '1_01',
      '1_01',
      '1_01',
      '1_01',
      '1_01',
      '0_01',
    ]),
    row('文德N102', '多媒体教室', 1, 120, [
      '1_01',
      '1_01',
      null,
      null,
      null,
      null,
      '1_04',
      '1_04',
      null,
      null,
      null,
    ]),
    row('文德C104', '实验室', 1, 36, free),
    row('文德N201', '多媒体教室', 2, 90, free),
    row('文德N202', '考研自习室', 2, 60, [
      null,
      null,
      null,
      null,
      null,
      '1_01',
      null,
      null,
      null,
      null,
      null,
    ]),
    row('文德N203', '多媒体教室', 2, 90, List<String?>.filled(11, '1_02')),
    row('文德N301', '大外部语音室', 3, 48, free),
    row('文德N302', '多媒体教室', 3, 150, [
      null,
      null,
      '1_01',
      '1_01',
      null,
      null,
      null,
      null,
      null,
      null,
      null,
    ]),
    row('文德S401', '教师办公室', 4, 0, free),
    row('室外教室-雷丁', '实验室', 0, 0, free),
    for (var i = 1; i <= 12; i++)
      row('文德N5${i.toString().padLeft(2, '0')}', '多媒体教室', 5, 60, free),
  ];
  return ClassroomDay(
    date: today,
    building: building,
    calendar: calendar,
    rooms: [for (final r in rows) Classroom.fromRow(r, 11)],
    fetchedAt: now,
  );
}

class _StudyFixture {
  _StudyFixture() {
    final now = DateTime.now();
    final staleAt = now.subtract(const Duration(days: 1));

    studentInfo = StudentInfoController.forTesting(
      readCache: () async {
        reads['student-info'] = (reads['student-info'] ?? 0) + 1;
        return _studentInfo(2025, '1', staleAt);
      },
      saveCache: (_) async {},
      fetch: () async {
        fetches['student-info'] = (fetches['student-info'] ?? 0) + 1;
        return _studentInfo(2026, '2', DateTime.now());
      },
      bindingCheck: () async => true,
    );
    academic = AcademicController.forTesting(
      readCache: () async {
        reads['academic'] = (reads['academic'] ?? 0) + 1;
        return _academicSummary('3.500', staleAt);
      },
      saveCache: (_) async {},
      fetch: () async {
        fetches['academic'] = (fetches['academic'] ?? 0) + 1;
        return _academicSummary('3.950', DateTime.now());
      },
      bindingCheck: () async => true,
    );
    score = ScoreController.forTesting(
      readCache: () async {
        reads['scores'] = (reads['scores'] ?? 0) + 1;
        return _scoreReport('2025-2026-2', '缓存课程', staleAt);
      },
      saveCache: (_) async {},
      fetch: () async {
        fetches['scores'] = (fetches['scores'] ?? 0) + 1;
        return _scoreReport('2026-2027-1', '最新课程', DateTime.now());
      },
      bindingCheck: () async => true,
    );
    innovation = InnovationCreditController.forTesting(
      readCache: () async {
        reads['innovation-credit'] = (reads['innovation-credit'] ?? 0) + 1;
        return _innovationCredit('12.0', '缓存双创项目', staleAt);
      },
      saveCache: (_) async {},
      fetch: () async {
        fetches['innovation-credit'] = (fetches['innovation-credit'] ?? 0) + 1;
        return _innovationCredit('18.5', '最新双创项目', DateTime.now());
      },
      bindingCheck: () async => true,
    );
    labor = LaborScoreController.forTesting(
      readCache: () async {
        reads['labor-score'] = (reads['labor-score'] ?? 0) + 1;
        return _laborScore('88', '2026-10-01', staleAt);
      },
      saveCache: (_) async {},
      fetch: () async {
        fetches['labor-score'] = (fetches['labor-score'] ?? 0) + 1;
        return _laborScore('96', '2026-11-20', DateTime.now());
      },
      bindingCheck: () async => true,
    );

    registry = AppRegistry([
      AppManifest.cardOnly(
        id: 'student-info',
        label: '本学期',
        studyCard: StudyCardContribution(
          builder: (_) => StudentInfoCard(controller: studentInfo),
          order: 10,
          onRefresh: studentInfo.refresh,
        ),
      ),
      AppManifest.cardOnly(
        id: 'academic',
        label: '学业概览',
        studyCard: StudyCardContribution(
          builder: (_) => AcademicSummaryCard(controller: academic),
          order: 20,
          onRefresh: academic.refresh,
        ),
      ),
      AppManifest(
        id: 'scores',
        label: '成绩查询',
        color: kScoreColor,
        icon: Icons.assessment_outlined,
        entry: (_) => ScorePage(controller: score),
        showInHomeGrid: false,
        studyCard: StudyCardContribution(
          builder: (_) => ScoreCard(controller: score),
          order: 30,
          onRefresh: score.refresh,
        ),
      ),
      AppManifest(
        id: 'innovation-credit',
        label: '双创学分',
        color: kInnovationColor,
        icon: Icons.lightbulb_outline,
        entry: (_) => InnovationCreditPage(controller: innovation),
        showInHomeGrid: false,
        studyCard: StudyCardContribution(
          builder: (_) => InnovationCreditCard(controller: innovation),
          order: 40,
          onRefresh: innovation.refresh,
        ),
      ),
      AppManifest(
        id: 'labor-score',
        label: '劳动教育系统',
        color: kLaborColor,
        icon: Icons.volunteer_activism_outlined,
        entry: (_) => const SizedBox.shrink(),
        showInHomeGrid: false,
        studyCard: StudyCardContribution(
          builder: (_) => LaborScoreCard(controller: labor),
          order: 50,
          onRefresh: labor.refresh,
        ),
      ),
    ]);
  }

  static const freshTexts = [
    '2026-2027-2',
    '3.950',
    '2026-2027-1',
    '最新双创项目',
    '核算于 11-20',
  ];

  final reads = <String, int>{};
  final fetches = <String, int>{};
  late final StudentInfoController studentInfo;
  late final AcademicController academic;
  late final ScoreController score;
  late final InnovationCreditController innovation;
  late final LaborScoreController labor;
  late final AppRegistry registry;

  int get totalReads => reads.values.fold(0, (a, b) => a + b);
  int get totalFetches => fetches.values.fold(0, (a, b) => a + b);

  void dispose() {
    studentInfo.dispose();
    academic.dispose();
    score.dispose();
    innovation.dispose();
    labor.dispose();
  }
}

StudentInfo _studentInfo(int year, String term, DateTime fetchedAt) =>
    StudentInfo(
      user: const PortalUser(
        name: '测试学生',
        studentId: '202512340001',
        categoryName: '本科生',
        deptName: '测试学院',
      ),
      semester: SemesterInfo(
        year: year,
        term: term,
        start: DateTime(year, 9, 1),
        end: DateTime(year + 1, 1, 20),
        maxWeeks: 20,
      ),
      fetchedAt: fetchedAt,
    );

AcademicSummary _academicSummary(String gpa, DateTime fetchedAt) =>
    AcademicSummary.fromJson({
      'XH': '202512340001',
      'YXZXF': '160',
      'YHXF': '80',
      'PJJD': '4.000',
      'GPA': gpa,
      'PJF': '90.0',
      'JQPJF': '89.5',
      'BJPM': '5 / 30',
      'ZYPM': '10 / 120',
      'KCTGL': '1',
      'XFJD': '50%',
    }, fetchedAt: fetchedAt);

ScoreReport _scoreReport(String term, String courseName, DateTime fetchedAt) =>
    ScoreReport(
      records: [
        ScoreRecord(
          term: term,
          courseName: courseName,
          courseCode: 'TEST-01',
          score: '92',
          credit: '3',
          gradePoint: '4.2',
          passStatus: '通过',
          examType: '',
          usualScore: '',
          finalScore: '',
          retakeType: '',
        ),
      ],
      fetchedAt: fetchedAt,
    );

InnovationCredit _innovationCredit(
  String total,
  String projectName,
  DateTime fetchedAt,
) => InnovationCredit(
  total: total,
  grade: '合格',
  items: [
    InnovationCreditItem(
      name: projectName,
      date: '2026-10-01',
      category1: '',
      category2: '',
      level: '',
      standardScore: '',
      score: '2',
      batch: '',
      status: '学校审核学分通过',
    ),
  ],
  fetchedAt: fetchedAt,
);

LaborScore _laborScore(String total, String updatedAt, DateTime fetchedAt) =>
    LaborScore(
      official: LaborResult(
        theory: '20',
        life: '20',
        service: '24',
        majorCourse: '12',
        majorContest: '12',
        majorTotal: '24',
        total: total,
        confirmed: '是',
        updatedAt: updatedAt,
        filed: '否',
        filedAt: '',
      ),
      liveLife: null,
      liveService: null,
      liveMajor: null,
      fetchedAt: fetchedAt,
    );

Widget _academicSummaryHost(AcademicController controller) => MaterialApp(
  theme: appLightTheme(),
  home: Scaffold(
    body: SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: AcademicSummaryCard(controller: controller),
      ),
    ),
  ),
);

AcademicRankSnapshot _rankSnapshot(String date, String majorRank) =>
    AcademicRankSnapshot(
      date: date,
      majorRank: majorRank,
      classRank: '5 / 30',
      fetchedAt: DateTime.parse('${date}T09:00:00'),
    );
