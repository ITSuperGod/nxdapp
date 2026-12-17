import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_snack_bar.dart';
import '../../core/colors.dart';
import 'aolan_announcements_view.dart';
import 'aolan_controller.dart';
import 'aolan_forms_view.dart';
import 'aolan_login_view.dart';
import 'aolan_messages_view.dart';
import 'aolan_models.dart';
import 'aolan_student_card_view.dart';
import 'aolan_widgets.dart';

/// 奥蓝学生管理系统原生小程序（只读）。
///
/// 独立账号密码 + 图形验证码登录，只保存会话 Cookie；登录后直接进入主界面，
/// 忽略学校的强制修改密码提示。四个板块：公告通知、我的消息、学生证、
/// 事务（个人信息、申请与测评只读状态）。
class AolanPage extends StatefulWidget {
  const AolanPage({super.key, this.controller});

  /// 可注入控制器；默认由本页创建并持有，离开页面时释放底层客户端。
  final AolanController? controller;

  @override
  State<AolanPage> createState() => _AolanPageState();
}

class _AolanPageState extends State<AolanPage> {
  late final AolanController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? AolanController();
    unawaited(_controller.ensureStarted());
  }

  @override
  void dispose() {
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('退出奥蓝登录？'),
        content: const Text('退出后将清除本机保存的奥蓝会话 Cookie，下次需要重新输入账号密码和验证码。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _controller.logout();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(AppSnackBar(content: const Text('已退出奥蓝登录')));
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final controller = _controller;
        return Scaffold(
          backgroundColor: palette.pageBg,
          appBar: AppBar(
            title: const Text('奥蓝'),
            actions: [
              if (controller.status == AolanAuthStatus.authenticated)
                IconButton(
                  tooltip: '退出登录',
                  onPressed: () => unawaited(_logout()),
                  icon: const Icon(Icons.logout_rounded),
                ),
            ],
          ),
          body: switch (controller.status) {
            AolanAuthStatus.checking => const AolanLoadingView(
              label: '正在检查奥蓝登录状态…',
            ),
            AolanAuthStatus.unauthenticated => AolanLoginView(
              controller: controller,
            ),
            AolanAuthStatus.authenticated => _AolanHomeTabs(
              controller: controller,
            ),
          },
        );
      },
    );
  }
}

class _AolanHomeTabs extends StatefulWidget {
  const _AolanHomeTabs({required this.controller});

  final AolanController controller;

  @override
  State<_AolanHomeTabs> createState() => _AolanHomeTabsState();
}

class _AolanHomeTabsState extends State<_AolanHomeTabs>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  int _lastIndex = -1;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this);
    _tabs.addListener(_onTabChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onTabChanged();
    });
  }

  @override
  void dispose() {
    _tabs.removeListener(_onTabChanged);
    _tabs.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (_tabs.indexIsChanging) return;
    final index = _tabs.index;
    if (index == _lastIndex) return;
    _lastIndex = index;
    _ensureTabLoaded(index);
  }

  void _ensureTabLoaded(int index) {
    final controller = widget.controller;
    switch (index) {
      case 0:
        unawaited(controller.loadAnnouncements());
      case 1:
        unawaited(controller.loadMessages());
      case 2:
        unawaited(controller.loadStudentCard());
      case 3:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final controller = widget.controller;
    return Column(
      children: [
        Material(
          color: palette.surface,
          child: TabBar(
            controller: _tabs,
            labelColor: palette.accent,
            unselectedLabelColor: palette.labelText,
            indicatorColor: palette.accent,
            dividerColor: palette.divider,
            tabs: const [
              Tab(text: '公告'),
              Tab(text: '消息'),
              Tab(text: '学生证'),
              Tab(text: '事务'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              AolanAnnouncementsView(controller: controller),
              AolanMessagesView(controller: controller),
              AolanStudentCardView(controller: controller),
              AolanFormsView(controller: controller),
            ],
          ),
        ),
      ],
    );
  }
}
