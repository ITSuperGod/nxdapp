import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/colors.dart';

/// 可折叠的整月日历 / 周条。
///
/// 展开时显示整月网格，收起后只保留一行周条；在日历上向上滑可收起、向下滑可展开，
/// 也保留「收起日历 / 展开日历」按钮。日期底色按当天条目数分档，右上角 `new`
/// 表示同步后有更新。
class CollapsingCalendar extends StatefulWidget {
  const CollapsingCalendar({
    super.key,
    required this.expandedHeight,
    required this.collapsed,
    required this.onToggle,
    required this.selectedDate,
    required this.month,
    required this.countFor,
    required this.isBadged,
    required this.onSelectDate,
    required this.onMonthChanged,
  });

  /// 展开时的高度，由首页按可用空间分配。
  final double expandedHeight;

  /// 是否处于收起状态。
  final bool collapsed;
  final VoidCallback onToggle;

  final DateTime selectedDate;

  /// 当前显示的月份（当地零点所在月）。
  final DateTime month;
  final int Function(DateTime day) countFor;
  final bool Function(DateTime day) isBadged;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<DateTime> onMonthChanged;

  @override
  State<CollapsingCalendar> createState() => _CollapsingCalendarState();
}

class _CollapsingCalendarState extends State<CollapsingCalendar> {
  static const _centerPage = 12000;
  static const _monthAnchor = (year: 2000, month: 1);
  static final DateTime _weekAnchor = DateTime(2000, 1, 3);
  static const _collapsedHeight = 80.0;
  static const _toggleHeight = 32.0;

  late final PageController _monthController = PageController(
    initialPage: _monthPage(widget.month),
  );
  late final PageController _weekController = PageController(
    initialPage: _weekPage(widget.selectedDate),
  );

  bool _syncingPager = false;

  static int _monthPage(DateTime month) =>
      _centerPage +
      (month.year - _monthAnchor.year) * 12 +
      (month.month - _monthAnchor.month);

  static DateTime _monthOfPage(int page) {
    final offset = page - _centerPage;
    final year = _monthAnchor.year + (offset ~/ 12);
    final month = _monthAnchor.month + (offset % 12);
    return DateTime(year + ((month - 1) ~/ 12), ((month - 1) % 12) + 1);
  }

  static int _weekPage(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    final diff = day.difference(_weekAnchor).inDays;
    return _centerPage + (diff / 7).floor();
  }

  static DateTime _weekStartOfPage(int page) =>
      _weekAnchor.add(Duration(days: (page - _centerPage) * 7));

  @override
  void didUpdateWidget(covariant CollapsingCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = _monthPage(widget.month);
    if (_monthController.hasClients &&
        (_monthController.page?.round() ?? target) != target) {
      _jumpMonth(target);
    }
    final weekTarget = _weekPage(widget.selectedDate);
    if (_weekController.hasClients &&
        (_weekController.page?.round() ?? weekTarget) != weekTarget) {
      _jumpWeek(weekTarget);
    }
  }

  void _jumpMonth(int target) {
    _syncingPager = true;
    _monthController
        .animateToPage(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() => _syncingPager = false);
  }

  void _jumpWeek(int target) {
    _syncingPager = true;
    _weekController
        .animateToPage(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() => _syncingPager = false);
  }

  void _onMonthPageChanged(int page) {
    if (_syncingPager) return;
    final month = _monthOfPage(page);
    if (month.year == widget.month.year && month.month == widget.month.month) {
      return;
    }
    final maxDay = DateUtils.getDaysInMonth(month.year, month.month);
    final day = math.min(widget.selectedDate.day, maxDay);
    widget.onMonthChanged(month);
    widget.onSelectDate(DateTime(month.year, month.month, day));
  }

  void _onWeekPageChanged(int page) {
    if (_syncingPager) return;
    final weekStart = _weekStartOfPage(page);
    final weekday = widget.selectedDate.weekday;
    final date = weekStart.add(Duration(days: weekday - 1));
    if (DateUtils.isSameDay(date, widget.selectedDate)) return;
    widget.onSelectDate(date);
  }

  void _handleVerticalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity < -200 && !widget.collapsed) {
      widget.onToggle();
    } else if (velocity > 200 && widget.collapsed) {
      widget.onToggle();
    }
  }

  @override
  void dispose() {
    _monthController.dispose();
    _weekController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragEnd: _handleVerticalDragEnd,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            height: widget.collapsed ? _collapsedHeight : widget.expandedHeight,
            child: widget.collapsed
                ? _buildWeekStrip(context)
                : _buildMonth(context),
          ),
        ),
        SizedBox(
          height: _toggleHeight,
          child: TextButton(
            onPressed: widget.onToggle,
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              widget.collapsed ? '展开日历' : '收起日历',
              style: TextStyle(fontSize: 12, color: palette.hint),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMonth(BuildContext context) {
    return Column(
      children: [
        _weekdayHeader(context),
        Expanded(
          child: PageView.builder(
            controller: _monthController,
            onPageChanged: _onMonthPageChanged,
            itemCount: _centerPage * 2,
            itemBuilder: (context, page) {
              final pageMonth = _monthOfPage(page);
              final pageOffset = pageMonth.weekday - 1;
              final pageStart = pageMonth.subtract(Duration(days: pageOffset));
              final pageRows =
                  ((pageOffset +
                          DateUtils.getDaysInMonth(
                            pageMonth.year,
                            pageMonth.month,
                          )) +
                      6) ~/
                  7;
              return LayoutBuilder(
                builder: (context, pageConstraints) {
                  // 正常屏幕按原版 48 高；极端窄高时收缩，避免溢出。
                  final rowHeight = math.min(
                    48.0,
                    pageConstraints.maxHeight / pageRows,
                  );
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        for (var row = 0; row < pageRows; row++)
                          SizedBox(
                            height: rowHeight,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (var column = 0; column < 7; column++)
                                  Expanded(
                                    child: Padding(
                                      padding: EdgeInsets.only(
                                        right: column == 6 ? 0 : 4,
                                      ),
                                      child: _buildDay(
                                        context,
                                        pageStart.add(
                                          Duration(days: row * 7 + column),
                                        ),
                                        inMonth:
                                            pageStart
                                                .add(
                                                  Duration(
                                                    days: row * 7 + column,
                                                  ),
                                                )
                                                .month ==
                                            pageMonth.month,
                                        enabled:
                                            page == _monthPage(widget.month),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            '灰 0 · 蓝 1–2 · 黄 3–4 · 橙 5+ 条日程',
            style: TextStyle(fontSize: 11, color: AppPalette.of(context).hint),
          ),
        ),
      ],
    );
  }

  Widget _buildWeekStrip(BuildContext context) {
    return PageView.builder(
      controller: _weekController,
      onPageChanged: _onWeekPageChanged,
      itemCount: _centerPage * 2,
      itemBuilder: (context, page) {
        final weekStart = _weekStartOfPage(page);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var day = 0; day < 7; day++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: day == 6 ? 0 : 4),
                    child: _buildDay(
                      context,
                      weekStart.add(Duration(days: day)),
                      inMonth: true,
                      enabled: true,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _weekdayHeader(BuildContext context) {
    const labels = ['一', '二', '三', '四', '五', '六', '日'];
    final palette = AppPalette.of(context);
    return SizedBox(
      height: 32,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            for (final label in labels)
              Expanded(
                child: Center(
                  child: Text(
                    label,
                    style: TextStyle(fontSize: 11, color: palette.hint),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDay(
    BuildContext context,
    DateTime date, {
    required bool inMonth,
    required bool enabled,
  }) {
    final palette = AppPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final count = widget.countFor(date);
    final selected = DateUtils.isSameDay(date, widget.selectedDate);
    final today = DateUtils.isSameDay(date, DateTime.now());
    final badged = widget.isBadged(date);
    final background = switch (count) {
      >= 5 => palette.accent.withValues(alpha: 0.40),
      >= 3 => palette.accent.withValues(alpha: 0.26),
      >= 1 => palette.accent.withValues(alpha: 0.13),
      _ => scheme.surfaceContainerHighest,
    };
    final labelColor = inMonth ? palette.titleText : palette.hint;
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Semantics(
        label:
            '${date.year}年${date.month}月${date.day}日，$count条日程'
            '${today ? '，今天' : ''}${selected ? '，已选中' : ''}'
            '${badged ? '，有更新' : ''}',
        button: true,
        selected: selected,
        child: Material(
          color: background,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: enabled ? () => widget.onSelectDate(date) : null,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: selected
                    ? Border.all(color: palette.accent, width: 2)
                    : today
                    ? Border.all(color: palette.divider)
                    : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '${date.day}',
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.1,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: labelColor,
                    ),
                  ),
                  if (badged)
                    Text(
                      'new',
                      style: TextStyle(
                        fontSize: 9,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: palette.danger,
                      ),
                    )
                  else if (count > 0)
                    Text(
                      '$count条',
                      style: TextStyle(
                        fontSize: 9,
                        height: 1.2,
                        color: labelColor.withValues(alpha: 0.8),
                      ),
                    )
                  else if (today)
                    Text(
                      '今天',
                      style: TextStyle(
                        fontSize: 9,
                        height: 1.2,
                        color: palette.hint,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
