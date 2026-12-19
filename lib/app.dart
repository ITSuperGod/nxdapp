import 'dart:async';
import 'dart:io' show Platform;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import 'core/academic/course_credits.dart';
import 'core/app_info.dart';
import 'core/app_snack_bar.dart';
import 'core/auth/portal_captcha.dart';
import 'core/auth/portal_sms.dart';
import 'core/auth/student_academic_info.dart';
import 'core/logging/app_log.dart';
import 'core/network/vpn_gateway.dart';
import 'core/navigation/app_page.dart';
import 'core/privacy/privacy_consent.dart';
import 'core/privacy/privacy_consent_dialog.dart';
import 'core/navigation/app_navigation.dart';
import 'core/refresh/silent_refresh.dart';
import 'core/schedule/calendar_source.dart';
import 'core/schedule/external_calendar_todos.dart';
import 'core/schedule/weekly_classes.dart';
import 'core/theme.dart';
import 'core/theme_mode.dart';
import 'core/ui/portal_captcha_dialog.dart';
import 'core/ui/portal_sms_dialog.dart';
import 'core/ui/system_bars.dart';
import 'core/update/update_controller.dart';
import 'mini_apps/calendar/calendar_controller.dart';
import 'mini_apps/chaoxing_work/chaoxing_work_calendar_opener.dart';
import 'mini_apps/chaoxing_work/chaoxing_work_parser.dart';
import 'mini_apps/score/score_course_credit_source.dart';
import 'mini_apps/student_info/student_info_academic_source.dart';
import 'mini_apps/timetable/timetable_calendar_source.dart';
import 'mini_apps/timetable/timetable_change_alert.dart';
import 'mini_apps/timetable/timetable_controller.dart';
import 'mini_apps/timetable/timetable_lifecycle.dart';
import 'mini_apps/timetable/timetable_notify_bridge.dart';
import 'mini_apps/timetable/timetable_week_classes.dart';
import 'router.dart';
import 'shell/privacy/privacy_policy_page.dart';
import 'shell/profile/about/update_dialog.dart';

/// 「星历」根组件：主题、路由、隐私同意、门户验证码弹窗与生命周期协调。
class XingliApp extends StatefulWidget {
  const XingliApp({
    super.key,
    this.consent,
    this.networkChanges,
    this.vpnGateway,
  });

  /// 隐私政策同意状态。传入时一定会在未选择时弹出同意框；默认只在真机上弹出。
  final PrivacyConsent? consent;

  /// 网络监听回归可注入事件源与网关，真机默认沿用插件和共享实例。
  @visibleForTesting
  final Stream<List<ConnectivityResult>>? networkChanges;
  @visibleForTesting
  final VpnGateway? vpnGateway;

  @override
  State<XingliApp> createState() => _XingliAppState();
}

class _XingliAppState extends State<XingliApp> with WidgetsBindingObserver {
  static final _log = AppLog.logger('app.lifecycle');
  final _navigation = AppNavigationController();
  late final String? _systemTimetableRoute = _initialTimetableRoute();
  late final GoRouter _router = buildRouter(
    navigation: _navigation,
    ignorePlatformInitialRoute: _systemTimetableRoute != null,
  );
  late final _consent = widget.consent ?? PrivacyConsent.instance;
  late final _vpnGateway = widget.vpnGateway ?? VpnGateway.instance;
  bool _consentPendingSet = false;
  int _timetableFocusToken = 0;
  bool get _askConsent =>
      widget.consent != null ||
      (!kIsWeb &&
          Platform.isAndroid &&
          !Platform.environment.containsKey('FLUTTER_TEST'));

  /// 全局 SnackBar 入口：用户主动刷新成功后在这里弹一次「已更新」。
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  /// 会话过期后自动重登时，CAS 要求图形验证码就弹这个对话框。
  late final _captchaHandler = _showCaptchaDialog;

  /// 学校要求短信/动态码二次认证时，弹这个对话框。
  late final _smsHandler = _showSmsDialog;

  /// 上一次「已更新」提示的时间：下拉会并发刷新多个模块，同批成功只弹一次。
  DateTime? _lastUpdatedAt;
  bool _updatePromptVisible = false;
  bool _updatePromptQueued = false;
  StreamSubscription<List<ConnectivityResult>>? _networkSubscription;
  String? _network;
  Timer? _networkDebounce;

  Uri? _parseTimetableUri(String route) {
    final uri = Uri.tryParse(route);
    return uri != null &&
            !uri.hasScheme &&
            !uri.hasAuthority &&
            uri.path == '/apps/timetable'
        ? uri
        : null;
  }

  String? _initialTimetableRoute() {
    final route = WidgetsBinding.instance.platformDispatcher.defaultRouteName;
    return _parseTimetableUri(route) != null ? route : null;
  }

  @override
  void initState() {
    super.initState();
    if (_systemTimetableRoute case final route?) {
      final uri = _parseTimetableUri(route)!;
      final focusTomorrow = uri.queryParameters['focus'] == 'tomorrow';
      final widgetAction =
          uri.queryParameters['week'] == 'next' ||
          uri.queryParameters['open'] == 'widgetSettings';
      final focusToken = focusTomorrow ? ++_timetableFocusToken : null;
      final launchExtra = widgetAction
          ? TimetableWidgetLaunchRequest(focusToken: focusToken)
          : focusTomorrow
          ? TimetableLaunchExtra(focusToken: focusToken)
          : timetableDirectLaunch;
      // Navigator挂载前建立首页匹配，push才能保留返回栈，不先绘制首页。
      _router.routerDelegate.setNewRoutePath(
        _router.configuration.findMatch(Uri.parse('/')),
      );
      _router.push(
        AppNavigation.locationInBranch(route, 0),
        extra: launchExtra,
      );
    }
    // 校园地图等通过 core 接口读本周课程，由壳把课表的实现登记进去。
    WeeklyClasses.source ??= const TimetableWeeklyClasses();
    // 首页日程通过同一方式读取课程与考试，不复制课表的存储与展开逻辑。
    CalendarSchool.source ??= TimetableCalendarSource();
    // 学习通作业等外部来源通过它把只读任务同步为日历待办。
    CalendarExternalTodos.sink ??=
        CalendarController.instance.syncExternalTodos;
    CalendarExternalTodos.openers[chaoxingCalendarTodoSource] ??=
        openChaoxingWorkFromCalendar;
    StudentAcademics.source ??= StudentInfoAcademicSource.instance;
    // 培养计划通过成绩查询判断课程是否已获学分，不直接依赖成绩小程序。
    CourseCredits.source ??= const ScoreCourseCreditSource();
    // 会话过期重登时 CAS 仍要图形验证码，统一由壳层弹窗询问用户。
    PortalCaptchaGate.instance.handler = _captchaHandler;
    // 学校要求多因子二次认证时，同样由壳层收集一次性验证码。
    PortalSmsGate.instance.handler = _smsHandler;
    // 明暗模式已在 main 的首帧预加载中读取（AppThemeMode.load 会复用同一次读取）。
    PrivacyConsent.openPolicy = (context) => Navigator.of(
      context,
      rootNavigator: true,
    ).push(AppPageRoute<void>(builder: (_) => const PrivacyPolicyPage()));
    if (_askConsent && _consent.value == PrivacyDecision.undecided) {
      _consentPendingSet = true;
      PrivacyConsent.dialogPending.value = true;
    }
    if (_askConsent) unawaited(_showConsentIfNeeded());
    // 点击上课提醒 / 桌面小组件 → 打开课表（今天所在周）。
    final bridge = TimetableNotifyBridge.instance;
    bridge.setRouteHandler(_openRoute);
    bridge.takeLaunchRoute().then((r) {
      if (r == null) return;
      final initial = _systemTimetableRoute;
      if (initial != null &&
          (r == initial ||
              (_parseTimetableUri(r) != null &&
                  AppNavigation.locationInBranch(r, 0) ==
                      AppNavigation.locationInBranch(initial, 0)))) {
        return;
      }
      _openRoute(r);
    });
    WidgetsBinding.instance.addObserver(this);
    PrivacyConsent.dialogPending.addListener(_onPrivacyDialogPendingChanged);
    SilentRefresh.updated.addListener(_onRefreshUpdated);
    if (_autoUpdateEnabled) unawaited(_autoCheckForUpdates());
    if (widget.networkChanges != null ||
        (!kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST'))) {
      try {
        _networkSubscription =
            (widget.networkChanges ?? Connectivity().onConnectivityChanged)
                .listen(
                  (results) {
                    final names = results.map((result) => result.name).toList()
                      ..sort();
                    final current = names.join(',');
                    final previous = _network;
                    _network = current;
                    // 插件首次黏性事件只初始化网络快照，不代表一次出口变化。
                    if (previous == null) return;
                    if (previous != current) {
                      _networkDebounce?.cancel();
                      final gateway = _vpnGateway;
                      if (results.isNotEmpty &&
                          results.every(
                            (result) => result == ConnectivityResult.none,
                          )) {
                        unawaited(gateway.disconnected());
                        return;
                      }
                      _log.info(
                        'network.changed',
                        fields: {'connection_types': names},
                      );
                      _networkDebounce = Timer(
                        const Duration(milliseconds: 400),
                        () {
                          // 断开态也解除后台退避；Connecting 变 Ready 后仍需完成探活。
                          unawaited(gateway.networkChanged());
                        },
                      );
                    }
                  },
                  onError: (Object error, StackTrace stackTrace) {
                    _log.warning(
                      'network.listener_failed',
                      error: error,
                      stackTrace: stackTrace,
                    );
                  },
                );
      } catch (error, stackTrace) {
        _log.warning(
          'network.listener_unavailable',
          error: error,
          stackTrace: stackTrace,
        );
        // 平台无网络监听时，仍由请求前的健康检查恢复隧道。
      }
    }
  }

  /// 首次启动或隐私政策版本更新后，在首帧后弹出一次同意框。
  Future<void> _showConsentIfNeeded() async {
    try {
      await _consent.load();
      if (_consent.value != PrivacyDecision.undecided || !mounted) return;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await _navigation.gestureFinished;
      if (!mounted) return;
      final navigatorContext =
          _router.routerDelegate.navigatorKey.currentContext;
      if (navigatorContext != null && navigatorContext.mounted) {
        await showPrivacyConsentDialog(navigatorContext, consent: _consent);
      }
    } catch (error, stackTrace) {
      _log.warning(
        'consent.dialog_failed',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      if (_consentPendingSet) {
        _consentPendingSet = false;
        PrivacyConsent.dialogPending.value = false;
      }
    }
  }

  void _openRoute(String route) => unawaited(_showTimetableRoute(route));

  /// 真机（安卓与 iOS）才检查更新：widget 测试没有网络与平台通道。
  bool get _autoUpdateEnabled =>
      !kIsWeb &&
      (Platform.isAndroid || Platform.isIOS) &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  /// 启动与回到前台时静默检查（24 小时最多一次），有新版本直接弹出更新面板。
  Future<void> _autoCheckForUpdates() async {
    if (_updatePromptVisible) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await AppUpdateController.instance.maybeAutoCheck();
    if (!mounted) return;
    await _presentUpdatePrompt();
  }

  /// 隐私同意弹窗关闭后，补弹此前因弹窗互斥而延后的更新面板。
  void _onPrivacyDialogPendingChanged() {
    if (!_updatePromptQueued || PrivacyConsent.dialogPending.value) return;
    unawaited(_presentUpdatePrompt());
  }

  /// 在根导航上直接弹出更新面板；与隐私同意弹窗互斥，同一版本不重复自动弹。
  Future<void> _presentUpdatePrompt() async {
    if (!mounted || _updatePromptVisible) return;
    final controller = AppUpdateController.instance;
    if (!controller.shouldAutoPromptUpdate) return;
    if (PrivacyConsent.dialogPending.value) {
      _updatePromptQueued = true;
      return;
    }
    _updatePromptQueued = false;
    _updatePromptVisible = true;
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await _navigation.gestureFinished;
      if (!mounted) return;
      final context = await _rootNavigatorContext();
      if (context == null || !context.mounted) return;
      if (PrivacyConsent.dialogPending.value) {
        _updatePromptQueued = true;
        return;
      }
      await showAppUpdateDialog(context, controller);
    } catch (error, stackTrace) {
      _log.warning(
        'update.dialog_failed',
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      _updatePromptVisible = false;
    }
  }

  /// 后台自动重登需要验证码时，等根导航可用后弹出一次输入框。
  Future<String?> _showCaptchaDialog(PortalCaptchaChallenge challenge) async {
    final context = await _rootNavigatorContext();
    if (context == null || !context.mounted) return null;
    return showPortalCaptchaDialog(context, challenge);
  }

  /// 二次认证需要用户输入一次性验证码时弹框。
  Future<String?> _showSmsDialog(PortalSmsChallenge challenge) async {
    final context = await _rootNavigatorContext();
    if (context == null || !context.mounted) return null;
    return showPortalSmsDialog(context, challenge);
  }

  Future<BuildContext?> _rootNavigatorContext() async {
    for (var attempt = 0; attempt < 20; attempt++) {
      final context = _router.routerDelegate.navigatorKey.currentContext;
      if (context != null && context.mounted) return context;
      if (!mounted) return null;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return null;
  }

  Future<void> _showTimetableRoute(String route) async {
    // 只接受站内课表路由，防止外部 Intent 注入任意跳转。
    final uri = _parseTimetableUri(route);
    if (!mounted || uri == null) {
      return;
    }
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await _navigation.gestureFinished;
    if (!mounted) return;
    final releaseAlertDefer =
        TimetableChangeAlertCoordinator.deferPresentation();
    try {
      final ctl = TimetableController.instance;
      await ctl.ensureLocalReady();
      if (!mounted) return;
      if (ctl.viewingScheduleId != ctl.primaryScheduleId) {
        await ctl.switchViewingSchedule(ctl.primaryScheduleId);
        if (!mounted) return;
      }
      _navigation.activate(0);
      final target = AppNavigation.locationInBranch(route, 0);
      final targetPath = Uri.parse(target).path;
      // 旧版本箭头可能仍留在 Launcher 缓存里；新版在组件内切换周次。
      final nextWeek = uri.queryParameters['week'] == 'next';
      final widgetAction =
          nextWeek || uri.queryParameters['open'] == 'widgetSettings';
      // 重复点击复用已打开的课表页，保留首页作为返回落点。
      final matches = _router.routerDelegate.currentConfiguration.matches;
      bool containsTimetable(List<RouteMatchBase> matches) => matches.any(
        (match) => match is ShellRouteMatch
            ? containsTimetable(match.matches)
            : match is ImperativeRouteMatch &&
                  match.matches.uri.path == targetPath,
      );
      final hasTimetable = containsTimetable(matches);
      if (hasTimetable) {
        final navigator = _navigation.branchNavigatorKeys[0].currentState;
        if (navigator == null) return;
        while (mounted) {
          final top = _navigation.topRouteInBranch(0);
          final hasLocalRoute = top != null && top.settings is! Page<dynamic>;
          if (_router.state.uri.path == targetPath &&
              !(widgetAction && hasLocalRoute)) {
            break;
          }
          final before = _router.routerDelegate.currentConfiguration;
          final popResult = top?.settings.name == kTimetableChangeAlertRouteName
              ? kTimetableChangeAlertDeferAcknowledge
              : null;
          if (!await navigator.maybePop(popResult) || !mounted) return;
          await WidgetsBinding.instance.endOfFrame;
          // 本地子页不改 URI；用实际顶层路由判断是否退出，并尊重内容保护。
          if (!mounted ||
              (identical(top, _navigation.topRouteInBranch(0)) &&
                  before == _router.routerDelegate.currentConfiguration)) {
            return;
          }
        }
      }
      final focusTomorrow = uri.queryParameters['focus'] == 'tomorrow';
      final focusToken = focusTomorrow ? ++_timetableFocusToken : null;
      final launchExtra = widgetAction
          ? TimetableWidgetLaunchRequest(focusToken: focusToken)
          : focusTomorrow
          ? TimetableLaunchExtra(focusToken: focusToken)
          : timetableDirectLaunch;
      if (_router.state.uri.path == targetPath) {
        if (_router.state.uri.toString() != target ||
            focusTomorrow ||
            widgetAction) {
          final navigator = _navigation.branchNavigatorKeys[0].currentState;
          final top = _navigation.topRouteInBranch(0);
          if (navigator != null &&
              top?.settings.name == kTimetableChangeAlertRouteName) {
            await navigator.maybePop(kTimetableChangeAlertDeferAcknowledge);
            if (!mounted) return;
            await WidgetsBinding.instance.endOfFrame;
            if (!mounted) return;
          }
          _router.replace(target, extra: launchExtra);
        }
        return;
      }
      _router.push(target, extra: launchExtra);
    } finally {
      releaseAlertDefer();
    }
  }

  /// 用户主动刷新成功后的统一轻提示。
  ///
  /// issue #31 的口径是「不展示更新过程、不展示失败，只展示更新成功」：失败与
  /// 网络重试只写诊断日志，成功才给这一次反馈。
  void _onRefreshUpdated() {
    final messenger = _messengerKey.currentState;
    if (messenger == null) return;
    // 一次下拉会并发刷新多张卡，逐个成功都会通知；400ms 内的连续通知只弹一次。
    final now = DateTime.now();
    final last = _lastUpdatedAt;
    if (last != null &&
        now.difference(last) < const Duration(milliseconds: 400)) {
      return;
    }
    _lastUpdatedAt = now;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        AppSnackBar(
          // 上游 0.2.6 起底部提示统一用 AppSnackBar（成功用对勾图标）。
          tone: AppSnackBarTone.success,
          content: const Text('已更新'),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _log.debug('state.changed', fields: {'state': state.name});
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_vpnGateway.setForeground(false));
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_vpnGateway.setForeground(true));
    }
    if (state == AppLifecycleState.resumed) {
      unawaited(AppLog.collectNativeDiagnostics());
      if (_autoUpdateEnabled) unawaited(_autoCheckForUpdates());
    }
  }

  @override
  void dispose() {
    SilentRefresh.updated.removeListener(_onRefreshUpdated);
    PrivacyConsent.dialogPending.removeListener(_onPrivacyDialogPendingChanged);
    WidgetsBinding.instance.removeObserver(this);
    _networkSubscription?.cancel();
    _networkDebounce?.cancel();
    PrivacyConsent.openPolicy = null;
    if (PortalCaptchaGate.instance.handler == _captchaHandler) {
      PortalCaptchaGate.instance.handler = null;
    }
    if (PortalSmsGate.instance.handler == _smsHandler) {
      PortalSmsGate.instance.handler = null;
    }
    _navigation.dispose();
    _router.dispose();
    super.dispose();
    if (_consentPendingSet) {
      _consentPendingSet = false;
      PrivacyConsent.dialogPending.value = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    // 明暗模式由「我的 → 设置」选择，默认跟随系统。
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppThemeMode.instance,
      builder: (context, themeMode, _) => MaterialApp.router(
        title: kAppName,
        // 不显示右上角的 DEBUG 角标：CI 产物给日常安装使用。
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: _messengerKey,
        theme: appLightTheme(),
        darkTheme: appDarkTheme(),
        themeMode: themeMode,
        routerConfig: _router,
        // 课表同步时机：冷启动（远程）/ 回前台（本地）/ 网络恢复（远程）。
        // 系统栏默认样式随当前主题明暗；AppBar 和个别页面在其上覆盖自身区域。
        builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppSystemBars.of(context),
          child: TimetableLifecycleScope(
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}
