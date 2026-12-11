import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_registry.dart';
import '../../core/colors.dart';
import '../../core/navigation/app_navigation.dart';
import '../../mini_apps/calendar/calendar_controller.dart';
import '../../mini_apps/calendar/calendar_models.dart';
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
  final ScrollController _listController = ScrollController();
  bool _calendarCollapsed = false;
  bool _collapseUpdateScheduled = false;

  @override
  void initState() {
    super.initState();
    unawaited(_calendar.ensureStarted());
    // 冷启动每天只自动更新一次；加载与同步都在控制器内部去重。
    unawaited(_calendar.onAppStart());
  }

  @override
  void dispose() {
    _listController.dispose();
    super.dispose();
  }

  void _selectDate(DateTime date) {
    _calendar.selectDate(date);
    if (_listController.hasClients) {
      _listController.animateTo(
        0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    }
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
    final text = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加待办'),
        content: TextField(
          controller: text,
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
            onPressed: () => Navigator.of(context).pop(text.text),
            child: const Text('添加'),
          ),
        ],
      ),
    );
    text.dispose();
    if (value == null) return;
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
    return Scaffold(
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
          TextButton(onPressed: _calendar.selectToday, child: const Text('今天')),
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
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddMenu,
        tooltip: '添加日程',
        child: const Icon(Icons.add),
      ),
      body: ListenableBuilder(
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
              return Column(
                children: [
                  CollapsingCalendar(
                    expandedHeight: expandedHeight,
                    collapsed: _calendarCollapsed,
                    onToggle: () => setState(
                      () => _calendarCollapsed = !_calendarCollapsed,
                    ),
                    selectedDate: _calendar.selectedDate,
                    month: _calendar.visibleMonth,
                    countFor: _calendar.countFor,
                    isBadged: _calendar.isBadged,
                    onSelectDate: _selectDate,
                    onMonthChanged: _calendar.showMonth,
                  ),
                  Expanded(
                    child: NotificationListener<ScrollNotification>(
                      onNotification: _onListScroll,
                      child: _buildList(context),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  /// 列表向上滑过一小段后收起日历，滑回顶部时自动展开。
  bool _onListScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (notification.depth != 0 || metrics.axis != Axis.vertical) {
      return false;
    }
    if (!_calendarCollapsed && metrics.pixels > 48) {
      _setCalendarCollapsed(true);
    } else if (_calendarCollapsed && metrics.pixels <= 0) {
      _setCalendarCollapsed(false);
    }
    return false;
  }

  /// 滚动通知可能发生在布局阶段，延到帧末再改状态，避免 build 中 setState。
  void _setCalendarCollapsed(bool collapsed) {
    if (_calendarCollapsed == collapsed || _collapseUpdateScheduled) return;
    _collapseUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _collapseUpdateScheduled = false;
      if (!mounted || _calendarCollapsed == collapsed) return;
      setState(() => _calendarCollapsed = collapsed);
    });
  }

  Widget _buildList(BuildContext context) {
    final palette = AppPalette.of(context);
    final entries = _calendar.selectedEntries;
    final todos = _calendar.selectedTodos;
    return ListView(
      controller: _listController,
      padding: EdgeInsets.only(
        top: 4,
        bottom: 96 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        if (_calendar.message case final message?)
          _Banner(message: message, onClose: _calendar.clearMessage),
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
        if (todos.isNotEmpty) ...[
          _sectionHeader(context, '待办', '${todos.length} 项'),
          for (final todo in todos)
            CheckboxListTile(
              value: todo.done,
              onChanged: (value) =>
                  _calendar.toggleTodo(todo.id, value ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              title: Text(
                todo.title,
                style: TextStyle(
                  fontSize: 15,
                  color: todo.done ? palette.hint : palette.titleText,
                  decoration: todo.done ? TextDecoration.lineThrough : null,
                ),
              ),
              secondary: IconButton(
                tooltip: '删除待办',
                onPressed: () => _calendar.deleteTodo(todo.id),
                icon: Icon(Icons.close, size: 18, color: palette.hint),
              ),
            ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
          child: OutlinedButton.icon(
            onPressed: _showTodoDialog,
            icon: const Icon(Icons.add_task, size: 18),
            label: const Text('添加待办'),
          ),
        ),
      ],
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
      CalendarEntryKind.other => palette.warning,
      CalendarEntryKind.event =>
        entry.status == CalendarEventStatus.pending
            ? palette.warning
            : palette.accent,
    };
    final kindLabel = switch (entry.kind) {
      CalendarEntryKind.exam => '考试',
      CalendarEntryKind.course => '课程',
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
