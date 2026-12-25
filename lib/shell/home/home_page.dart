import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_registry.dart';
import '../../core/app_snack_bar.dart';
import '../../core/colors.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/schedule/external_calendar_todos.dart';
import '../../mini_apps/calendar/calendar_controller.dart';
import '../../mini_apps/calendar/calendar_models.dart';
import '../broadcast/broadcast_controller.dart';
import '../broadcast/broadcast_music.dart';
import '../broadcast/broadcast_settings.dart';
import '../broadcast/broadcast_widgets.dart';
import 'calendar_ai_sheet.dart';
import 'calendar_event_editor_sheet.dart';
import 'calendar_library_sheet.dart';
import 'collapsing_calendar.dart';

/// 首页：日程。可折叠整月日历 + 当天日程/待办列表。
class HomePage extends StatefulWidget {
  const HomePage({super.key, this.registry});

  final AppRegistry? registry;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final CalendarController _calendar = CalendarController.instance;

  /// 外层滚动（NestedScrollView 的头部 + 列表整体）控制器，滚动量就是日历的
  /// 折叠进度：0 展开、maxScrollExtent 收起。
  final ScrollController _scrollController = ScrollController();
  final GlobalKey<NestedScrollViewState> _nestedKey =
      GlobalKey<NestedScrollViewState>();
  final ValueNotifier<double> _collapseProgress = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_syncCollapseProgress);
    unawaited(_calendar.ensureStarted());
    // 冷启动每天只自动更新一次；加载与同步都在控制器内部去重。
    unawaited(_calendar.onAppStart());
    unawaited(BroadcastSettingsController.instance.load());
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_syncCollapseProgress)
      ..dispose();
    _collapseProgress.dispose();
    super.dispose();
  }

  /// 展开时月历的高度，由 `LayoutBuilder` 按屏幕高度算出，供折叠进度换算。
  double _expandedHeight = 384;

  /// 从展开到收起的滚动距离。
  double get _collapseRange =>
      math.max(1, _expandedHeight - CollapsingCalendar.collapsedHeight);

  /// 把外层滚动位置换算成 0–1 的折叠进度，只改 ValueNotifier，不触发重建。
  void _syncCollapseProgress() {
    if (!_scrollController.hasClients) return;
    final pixels = _scrollController.position.pixels;
    final value = (pixels / _collapseRange).clamp(0.0, 1.0);
    if ((value - _collapseProgress.value).abs() < 0.001) return;
    _collapseProgress.value = value;
  }

  void _selectDate(DateTime date) {
    _calendar.selectDate(date);
    final inner = _nestedKey.currentState?.innerController;
    if (inner != null && inner.hasClients && inner.offset > 0) {
      inner.animateTo(
        0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    }
  }

  /// 点「收起/展开日历」时把外层滚到对应位置，动画本身可被手势打断。
  void _toggleCalendar() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final collapse = _collapseProgress.value < 0.5;
    final target = collapse ? _collapseRange : 0.0;
    if ((target - position.pixels).abs() < 0.5) return;
    _scrollController.animateTo(
      target,
      duration: Duration(milliseconds: collapse ? 220 : 320),
      curve: collapse ? Curves.easeOutCubic : Curves.easeInOutCubic,
    );
  }

  /// 松手时如果停在半折叠状态，按速度和进度吸附到最近的一端。
  bool _onScrollEnd(ScrollEndNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (!_scrollController.hasClients) return false;
    final pixels = notification.metrics.pixels;
    // 已经展开或已收到底（后面是列表滚动），不用再吸附。
    if (pixels <= 0 || pixels >= _collapseRange) return false;
    final velocity = notification.dragDetails?.velocity.pixelsPerSecond.dy ?? 0;
    final progress = pixels / _collapseRange;
    final collapse = velocity < -220
        ? true
        : velocity > 220
        ? false
        : progress >= 0.5;
    final target = collapse ? _collapseRange : 0.0;
    if ((target - pixels).abs() < 0.5) return false;
    _scrollController.animateTo(
      target,
      duration: Duration(milliseconds: collapse ? 220 : 320),
      curve: collapse ? Curves.easeOutCubic : Curves.easeInOutCubic,
    );
    return false;
  }

  /// 点「今日播报」：先在本地拼文稿，再交给系统语音合成。
  Future<void> _startBroadcast() async {
    final outcome = await BroadcastController.instance.start();
    if (!mounted) return;
    final message = outcome.message;
    if (message == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      AppSnackBar(
        content: Text(message),
        tone: outcome.started ? AppSnackBarTone.warning : AppSnackBarTone.info,
      ),
    );
  }

  Future<void> _showAddMenu() async {
    final action = await showDialog<_AddAction>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('安排新的一天'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(_AddAction.ai),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('添加日程 · 记录灵感与安排'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(_AddAction.manual),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('手动添加日程'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(_AddAction.todo),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('添加待办'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(_AddAction.timetable),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('管理已导入的课表'),
            ),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case _AddAction.ai:
        await showCalendarAiSheet(context, _calendar);
      case _AddAction.manual:
        await showCalendarEventEditor(
          context,
          _calendar,
          initialDate: _calendar.selectedDate,
        );
      case _AddAction.todo:
        await _showTodoDialog();
      case _AddAction.timetable:
        AppNavigation.push(context, '/apps/timetable');
    }
  }

  Future<void> _showTodoDialog() async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => const _TodoDialog(),
    );
    if (value == null || !mounted) return;
    await _calendar.addTodo(value);
  }

  Future<void> _openEntry(CalendarEntry entry) async {
    final eventId = entry.eventId;
    if (eventId == null) {
      AppNavigation.push(context, '/apps/timetable');
      return;
    }
    final event = _calendar.events.where((e) => e.id == eventId).firstOrNull;
    if (event == null) return;
    await showCalendarEventEditor(context, _calendar, event: event);
  }

  Future<void> _openTodo(CalendarTodo todo) async {
    if (!todo.isExternal) return;
    final externalId = todo.externalId;
    if (externalId == null || externalId.isEmpty) return;
    final opened = await CalendarExternalTodos.open(
      context,
      CalendarExternalTodoAction(
        source: todo.source,
        externalId: externalId,
        title: todo.title,
        note: todo.note,
        payload: todo.payload,
      ),
    );
    if (opened || !mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(const SnackBar(content: Text('该来源暂不支持打开详情')));
  }

  Future<void> _deleteEvent(String id) async {
    final removed = await _calendar.deleteEvent(id);
    if (removed == null || !mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text('已删除「${removed.title}」'),
        action: SnackBarAction(
          label: '撤销',
          onPressed: () => _calendar.restoreEvent(removed),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final broadcast = BroadcastController.instance;
    final music = BroadcastMusicController.instance;
    final broadcastSettings = BroadcastSettingsController.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([broadcast, music, broadcastSettings]),
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: ListenableBuilder(
            listenable: _calendar,
            builder: (context, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${_calendar.selectedDate.year}年'
                  '${_calendar.selectedDate.month}月',
                  style: const TextStyle(fontSize: 19),
                ),
                Text(
                  _dateLabel(_calendar.selectedDate),
                  style: TextStyle(fontSize: 12, color: palette.hint),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: _calendar.selectToday,
              child: const Text('今天'),
            ),
            IconButton(
              tooltip: '检索日程',
              onPressed: () => showCalendarLibrarySheet(context, _calendar),
              icon: const Icon(Icons.search),
            ),
            ListenableBuilder(
              listenable: _calendar,
              builder: (context, _) => IconButton(
                tooltip: '更新课表与考试',
                onPressed: _calendar.syncing ? null : () => _calendar.syncNow(),
                icon: _calendar.syncing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync),
              ),
            ),
          ],
        ),
        floatingActionButton:
            broadcast.phase == BroadcastPhase.idle && !music.active
            ? FloatingActionButton(
                onPressed: _showAddMenu,
                tooltip: '添加日程',
                child: const Icon(Icons.add),
              )
            : null,
        body: Stack(
          children: [
            ListenableBuilder(
              listenable: _calendar,
              builder: (context, _) {
                if (_calendar.loading) {
                  return const Center(child: CircularProgressIndicator());
                }
                return LayoutBuilder(
                  builder: (context, constraints) {
                    // 与原版一致：展开 384，收起 80，折叠按钮 32。
                    final expandedHeight = math.min(
                      384.0,
                      math.max(240.0, constraints.maxHeight - 160),
                    );
                    _expandedHeight = expandedHeight;
                    // 头部内容只在日历数据变化时重建；折叠过程只重新裁剪 / 重绘，
                    // 避免滚动时反复重建 42 个日期格。
                    final calendar = CollapsingCalendar(
                      progress: _collapseProgress,
                      expandedHeight: expandedHeight,
                      selectedDate: _calendar.selectedDate,
                      month: _calendar.visibleMonth,
                      countFor: _calendar.countFor,
                      hasExam: _calendar.hasExam,
                      coursesCompleted: _calendar.coursesCompleted,
                      hasHomeworkDue: _calendar.hasHomeworkDue,
                      isBadged: _calendar.isBadged,
                      onSelectDate: _selectDate,
                      onMonthChanged: _calendar.showMonth,
                      onToggle: _toggleCalendar,
                    );
                    return NotificationListener<ScrollEndNotification>(
                      onNotification: _onScrollEnd,
                      child: NestedScrollView(
                        key: _nestedKey,
                        controller: _scrollController,
                        physics: const ClampingScrollPhysics(),
                        // 日历是 pinned 的持久头部：上滑时先收起日历，收完才滚列表；
                        // 下拉时列表先回顶，继续下拉才展开日历。
                        headerSliverBuilder: (context, innerBoxIsScrolled) => [
                          SliverPersistentHeader(
                            pinned: true,
                            delegate: _CalendarHeaderDelegate(
                              content: calendar,
                              expandedHeight: expandedHeight,
                            ),
                          ),
                        ],
                        body: _buildList(context),
                      ),
                    );
                  },
                );
              },
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: broadcast.phase != BroadcastPhase.idle
                  ? BroadcastBar(
                      controller: broadcast,
                      onShowScript: () =>
                          showBroadcastScriptSheet(context, broadcast),
                    )
                  : BroadcastMusicBar(controller: music),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildList(BuildContext context) {
    final palette = AppPalette.of(context);
    final entries = _calendar.selectedEntries;
    final todos = _calendar.selectedTodos;
    return ListView(
      padding: EdgeInsets.only(
        top: 4,
        bottom: 96 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        if (_calendar.message case final message?)
          _Banner(message: message, onClose: _calendar.clearMessage),
        BroadcastEntryCard(
          phase: BroadcastController.instance.phase,
          music: BroadcastMusicController.instance,
          musicEnabled: BroadcastSettingsController.instance.value.musicEnabled,
          onStart: _startBroadcast,
        ),
        // 学习通作业等待办排在课程/日程上面，点击外部作业可直接查看详情。
        if (todos.isNotEmpty) ...[
          _sectionHeader(context, '待办', '${todos.length} 项'),
          for (final todo in todos) _buildTodoRow(context, palette, todo),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
          child: OutlinedButton.icon(
            onPressed: _showTodoDialog,
            icon: const Icon(Icons.add_task, size: 18),
            label: const Text('添加待办'),
          ),
        ),
        _sectionHeader(
          context,
          '${_calendar.selectedDate.month}月'
              '${_calendar.selectedDate.day}日 · 日程',
          '${entries.length} 条',
        ),
        if (entries.isEmpty)
          _emptySchedule(context)
        else
          for (final entry in entries)
            _EntryRow(
              entry: entry,
              onTap: () => _openEntry(entry),
              onDelete: entry.eventId == null
                  ? null
                  : () => _deleteEvent(entry.eventId!),
            ),
      ],
    );
  }

  Widget _buildTodoRow(
    BuildContext context,
    AppPalette palette,
    CalendarTodo todo,
  ) {
    final externalId = todo.externalId?.trim() ?? '';
    final canOpen =
        todo.isExternal &&
        externalId.isNotEmpty &&
        CalendarExternalTodos.canOpen(todo.source);
    return ListTile(
      onTap: canOpen ? () => unawaited(_openTodo(todo)) : null,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: Checkbox(
        value: todo.done,
        onChanged: (value) => _calendar.toggleTodo(todo.id, value ?? false),
      ),
      title: Text(
        todo.title,
        style: TextStyle(
          fontSize: 15,
          color: todo.done ? palette.hint : palette.titleText,
          decoration: todo.done ? TextDecoration.lineThrough : null,
        ),
      ),
      subtitle: todo.note.trim().isEmpty
          ? null
          : Text(
              todo.note,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, height: 1.4, color: palette.hint),
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (canOpen)
            Icon(Icons.chevron_right, size: 18, color: palette.chevron),
          IconButton(
            tooltip: '删除待办',
            onPressed: () => _calendar.deleteTodo(todo.id),
            icon: Icon(Icons.close, size: 18, color: palette.hint),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String title, String trailing) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: palette.titleText,
              ),
            ),
          ),
          Text(trailing, style: TextStyle(fontSize: 12, color: palette.hint)),
        ],
      ),
    );
  }

  Widget _emptySchedule(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: palette.accent.withValues(alpha: 0.12),
            ),
            child: Icon(Icons.event_available, color: palette.accent),
          ),
          const SizedBox(height: 8),
          Text(
            '这一天还没有安排',
            style: TextStyle(fontSize: 14, color: palette.labelText),
          ),
          const SizedBox(height: 2),
          Text(
            '点右下角添加日程，或下拉更新课表与考试',
            style: TextStyle(fontSize: 12, color: palette.hint),
          ),
        ],
      ),
    );
  }

  static String _dateLabel(DateTime date) {
    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    return '${date.month}月${date.day}日 ${weekdays[date.weekday - 1]}';
  }
}

enum _AddAction { ai, manual, todo, timetable }

/// 首页日历的持久头部。
///
/// pinned 头部在折叠过程中会把子节点约束到「当前可见高度」。这里把裁剪高度
/// 显式算出来（`maxExtent - shrinkOffset`），再用固定高度的 `OverflowBox`
/// 让日历按展开尺寸完整布局，由 `ClipRect` 裁掉超出部分：日期格不会被压扁，
/// 滚动时也只重绘裁剪区域。[content] 在首页构建时创建一次，滚动过程中保持
/// 同一实例，因此不会每帧重建日期格。
class _CalendarHeaderDelegate extends SliverPersistentHeaderDelegate {
  _CalendarHeaderDelegate({
    required this.content,
    required this.expandedHeight,
  });

  final Widget content;
  final double expandedHeight;

  @override
  double get minExtent =>
      CollapsingCalendar.collapsedHeight + CollapsingCalendar.toggleHeight;

  @override
  double get maxExtent => expandedHeight + CollapsingCalendar.toggleHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final height = (maxExtent - shrinkOffset).clamp(minExtent, maxExtent);
    return SizedBox(
      height: height,
      width: double.infinity,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: maxExtent,
          maxHeight: maxExtent,
          child: content,
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _CalendarHeaderDelegate oldDelegate) =>
      oldDelegate.content != content ||
      oldDelegate.expandedHeight != expandedHeight;
}

class _Banner extends StatelessWidget {
  const _Banner({required this.message, required this.onClose});

  final String message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: palette.accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 13, color: palette.labelText),
            ),
          ),
          IconButton(
            tooltip: '关闭提示',
            onPressed: onClose,
            icon: Icon(Icons.close, size: 16, color: palette.hint),
          ),
        ],
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.onTap, this.onDelete});

  final CalendarEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final color = switch (entry.kind) {
      CalendarEntryKind.exam => palette.danger,
      CalendarEntryKind.course => palette.accent,
      // 情侣课表 / TA 的考试沿用暖粉语义，从语义色派生并随明暗自动调整对比度。
      CalendarEntryKind.partnerCourse || CalendarEntryKind.partnerExam =>
        Color.lerp(palette.danger, palette.accent, 0.4)!,
      CalendarEntryKind.other => palette.warning,
      CalendarEntryKind.event =>
        entry.status == CalendarEventStatus.pending
            ? palette.warning
            : palette.accent,
    };
    final kindLabel = switch (entry.kind) {
      CalendarEntryKind.exam => '考试',
      CalendarEntryKind.course => '课程',
      CalendarEntryKind.partnerCourse => 'TA的课',
      CalendarEntryKind.partnerExam => 'TA的考试',
      CalendarEntryKind.other => '其他',
      CalendarEntryKind.event => null,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Material(
        color: palette.surface,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border(left: BorderSide(color: color, width: 4)),
            ),
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            calendarTimeRange(entry),
                            style: TextStyle(fontSize: 12, color: color),
                          ),
                          if (kindLabel != null) ...[
                            const SizedBox(width: 8),
                            _Chip(text: kindLabel, color: color),
                          ],
                          if (entry.status == CalendarEventStatus.pending)
                            const SizedBox(width: 8),
                          if (entry.status == CalendarEventStatus.pending)
                            _Chip(text: '待确认', color: palette.warning),
                          if (entry.status ==
                              CalendarEventStatus.completed) ...[
                            const SizedBox(width: 8),
                            Text(
                              '已完成',
                              style: TextStyle(
                                fontSize: 11,
                                color: palette.hint,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        entry.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          color: palette.titleText,
                          decoration:
                              entry.status == CalendarEventStatus.completed
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      if (entry.location.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Row(
                            children: [
                              Icon(
                                Icons.place_outlined,
                                size: 13,
                                color: palette.hint,
                              ),
                              const SizedBox(width: 2),
                              Expanded(
                                child: Text(
                                  entry.location,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: palette.hint,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                if (onDelete != null)
                  IconButton(
                    tooltip: '删除',
                    onPressed: onDelete,
                    icon: Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: palette.hint,
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: palette.chevron,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 添加待办对话框；自行持有并释放输入控制器。
class _TodoDialog extends StatefulWidget {
  const _TodoDialog();

  @override
  State<_TodoDialog> createState() => _TodoDialogState();
}

class _TodoDialogState extends State<_TodoDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加待办'),
      content: TextField(
        controller: _text,
        autofocus: true,
        decoration: const InputDecoration(
          hintText: '要做什么？',
          border: OutlineInputBorder(),
        ),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_text.text),
          child: const Text('添加'),
        ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(text, style: TextStyle(fontSize: 10, color: color)),
  );
}
