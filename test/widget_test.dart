// 冒烟测试：注册表约束、日程首页、小程序跳转、底部页签与点击反馈。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:xingli/app.dart';
import 'package:xingli/core/app_manifest.dart';
import 'package:xingli/core/app_registry.dart';
import 'package:xingli/core/theme.dart';
import 'package:xingli/core/theme_mode.dart';
import 'package:xingli/mini_apps/campus_card/campus_card_page.dart';
import 'package:xingli/mini_apps/registry.dart';
import 'package:xingli/router.dart';
import 'package:xingli/shell/home/app_grid_item.dart';
import 'package:xingli/shell/study/study_page.dart';
import 'package:xingli/shell/toolbox/toolbox_page.dart';

Widget _buildEmptyStudyCard(BuildContext context) => const SizedBox.shrink();

Future<void> _pumpPhone(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(const XingliApp());
}

void main() {
  test('小程序注册表 id 全局唯一且入口完整', () {
    final ids = appRegistry.apps.map((m) => m.id).toList();
    expect(ids.toSet().length, ids.length, reason: 'id 重复会导致路由 /apps/:id 冲突');
    for (final m in appRegistry.byId.values) {
      expect(
        (m.entry == null) != (m.url == null),
        isTrue,
        reason: '${m.id} 必须恰好提供 entry（原生）或 url（H5）之一',
      );
    }
  });

  testWidgets('首页日程、工具箱宫格与课表卡片、我的页核心入口展示', (WidgetTester tester) async {
    await _pumpPhone(tester);

    expect(find.text('首页'), findsOneWidget);
    expect(find.text('工具箱'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
    expect(find.byTooltip('更新课表与考试'), findsOneWidget);
    expect(find.byTooltip('检索日程'), findsOneWidget);

    await tester.tap(find.text('工具箱'));
    await tester.pumpAndSettle();
    expect(find.text('课表'), findsOneWidget);
    expect(find.text('空教室'), findsOneWidget);
    expect(find.text('场馆预约'), findsOneWidget);
    expect(find.text('学习通作业'), findsOneWidget);
    expect(find.text('一卡通'), findsOneWidget);
    expect(find.text('吃什么'), findsOneWidget);
    expect(find.byType(AppGridItem), findsNWidgets(13));
    expect(find.byKey(const Key('home_card_title')), findsOneWidget);
    expect(find.byType(StudyPage), findsNothing);

    await tester.tap(find.text('学习'));
    await tester.pumpAndSettle();
    for (final label in const ['本学期', '学业概览', '成绩查询', '双创学分', '劳动教育系统']) {
      expect(find.text(label), findsOneWidget);
    }

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.text('统一门户'), findsOneWidget);
    expect(find.text('点击登录'), findsNothing);
    for (final label in ['设置', '关于']) {
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('点击空教室进入全屏小程序页（无底部页签）', (WidgetTester tester) async {
    await _pumpPhone(tester);
    await tester.tap(find.text('工具箱'));
    await tester.pumpAndSettle();

    final entry = find.byKey(const Key('toolbox_item_free-classroom'));
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();

    expect(find.text('空教室'), findsWidgets);
    expect(find.byType(BottomNavigationBar), findsNothing);
  });

  testWidgets('点击一卡通进入全屏小程序页并可返回（无底部页签）', (WidgetTester tester) async {
    await _pumpPhone(tester);
    await tester.tap(find.text('工具箱'));
    await tester.pumpAndSettle();

    final entry = find.byKey(const Key('toolbox_item_campus-card'));
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();

    expect(find.byType(CampusCardPage), findsOneWidget);
    expect(find.text('一卡通'), findsWidgets);
    expect(find.byType(BottomNavigationBar), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(CampusCardPage), findsNothing);
    expect(find.byType(ToolboxPage), findsOneWidget);
    expect(find.byKey(const Key('toolbox_item_campus-card')), findsOneWidget);
  });

  testWidgets('点击体测成绩先弹提示，取消后留在工具箱', (WidgetTester tester) async {
    await _pumpPhone(tester);
    await tester.tap(find.text('工具箱'));
    await tester.pumpAndSettle();

    final entry = find.text('体测成绩');
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();

    expect(find.text('体测成绩查询说明'), findsOneWidget);
    expect(find.text('继续'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(find.text('体测成绩查询说明'), findsNothing);
    expect(find.byType(ToolboxPage), findsOneWidget);
    expect(find.text('体测成绩'), findsOneWidget);
  });

  testWidgets('我的页进入设置并切换深色模式', (WidgetTester tester) async {
    addTearDown(() => AppThemeMode.instance.value = ThemeMode.system);
    await _pumpPhone(tester);

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    for (final label in ['跟随系统', '浅色', '深色']) {
      expect(find.text(label), findsOneWidget);
    }

    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();
    expect(AppThemeMode.instance.value, ThemeMode.dark);
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
    expect(
      Theme.of(tester.element(find.text('深色'))).brightness,
      Brightness.dark,
    );

    await tester.tap(find.text('浅色'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('浅色'))).brightness,
      Brightness.light,
    );
  });

  testWidgets('深色模式下从工具箱打开图书馆并返回', (tester) async {
    addTearDown(() => AppThemeMode.instance.value = ThemeMode.system);
    tester.view.physicalSize = const Size(400, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    AppThemeMode.instance.value = ThemeMode.dark;
    await tester.pumpWidget(const XingliApp());
    await tester.tap(find.text('工具箱'));
    await tester.pumpAndSettle();
    final entry = find.byKey(const Key('toolbox_item_library'));
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();

    final context = tester.element(find.text('馆藏查询'));
    expect(Theme.of(context).brightness, Brightness.dark);
    expect(find.text('我的借阅'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('馆藏查询'), findsNothing);
    expect(find.byType(ToolboxPage), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('路由和直接推入的页面支持返回', (tester) async {
    addTearDown(() => AppThemeMode.instance.value = ThemeMode.system);
    AppThemeMode.instance.value = ThemeMode.light;
    await _pumpPhone(tester);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    final context = tester.element(find.text('深色模式'));
    final settingsRoute = ModalRoute.of(context)! as PageRoute;
    final navigator = Navigator.of(context);
    expect(settingsRoute.isCurrent, isTrue);
    final builder = Theme.of(context)
        .pageTransitionsTheme
        .builders[TargetPlatform.android];
    expect(builder, isA<FadeForwardsPageTransitionsBuilder>());

    final detailRoute = MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('内部详情')),
    );
    navigator.push(detailRoute);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('内部详情'), findsNothing);
    expect(settingsRoute.isCurrent, isTrue);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('深色模式'), findsNothing);
    expect(find.text('统一门户'), findsOneWidget);
    expect(navigator.canPop(), isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('窄屏退场中途点击其他页签立即切换，切回原页签无残影', (tester) async {
    await _pumpPhone(tester);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('首页'), findsOneWidget);
    await tester.tap(find.text('工具箱'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('toolbox_item_timetable')), findsOneWidget);

    await tester.tap(find.text('学习'));
    await tester.pumpAndSettle();
    expect(find.text('本学期'), findsOneWidget);

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.text('统一门户'), findsOneWidget);
    expect(find.text('深色模式'), findsNothing);
  });

  testWidgets('仅提供学习卡片的模块深链显示不存在兜底页', (tester) async {
    final registry = AppRegistry([
      const AppManifest.cardOnly(
        id: 'card_only',
        label: '仅卡片',
        studyCard: StudyCardContribution(
          order: 0,
          builder: _buildEmptyStudyCard,
        ),
      ),
    ]);
    final router = buildRouter(registry: registry);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(theme: appLightTheme(), routerConfig: router),
    );
    router.go('/apps/card_only');
    await tester.pumpAndSettle();
    expect(find.text('小程序「card_only」不存在或已下线'), findsOneWidget);
  });

  testWidgets('全面屏底栏避让系统安全区且全局 SnackBar 不遮挡页签', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.padding = const FakeViewPadding(top: 43, bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(top: 43, bottom: 24);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const XingliApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    final tabButton = find.ancestor(
      of: find.text('首页'),
      matching: find.byType(InkWell),
    );
    expect(tester.getBottomLeft(tabButton).dy, lessThanOrEqualTo(844 - 24));

    final messenger = ScaffoldMessenger.of(tester.element(find.text('工具箱')));
    messenger.showSnackBar(const SnackBar(content: Text('已更新')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final scaffold = tester.widget<Scaffold>(
      find.byWidgetPredicate(
        (widget) => widget is Scaffold && widget.bottomNavigationBar != null,
      ),
    );
    expect(
      tester.getBottomLeft(find.byType(SnackBar)).dy,
      lessThanOrEqualTo(
        tester.getTopLeft(find.byWidget(scaffold.bottomNavigationBar!)).dy,
      ),
    );
  });
}
