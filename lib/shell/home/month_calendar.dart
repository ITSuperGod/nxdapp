import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/colors.dart';

/// 整月日历：左右滑动翻月，点日期选中，右上角 `new` 表示同步后有更新。
///
/// 展开后始终显示整月网格，不提供折叠；日期底色按当天条目数分档。
class MonthCalendar extends StatefulWidget {
  const MonthCalendar({
    super.key,
    required this.height,
    required this.selectedDate,
    required this.month,
    required this.countFor,
    required this.isBadged,
    required this.onSelectDate,
    required this.onMonthChanged,
  });

  /// 日历总高度，由首页按可用空间分配。
  final double height;

  final DateTime selectedDate;

  /// 当前显示的月份（当地零点所在月）。
  final DateTime month;
  final int Function(DateTime day) countFor;
  final bool Function(DateTime day) isBadged;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<DateTime> onMonthChanged;

  @override
  State<MonthCalendar> createState() => _MonthCalendarState();
}

class _MonthCalendarState extends State<MonthCalendar> {
  static const _centerPage = 12000;
  static const _monthAnchor = (year: 2000, month: 1);

  late final PageController _monthController = PageController(
    initialPage: _monthPage(widget.month),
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

  @override
  void didUpdateWidget(covariant MonthCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = _monthPage(widget.month);
    if (_monthController.hasClients &&
        (_monthController.page?.round() ?? target) != target) {
      _jumpMonth(target);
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

  @override
  void dispose() {
    _monthController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.height,
      child: Column(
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
                final pageStart = pageMonth.subtract(
                  Duration(days: pageOffset),
                );
                return Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: Column(
                    children: [
                      for (var row = 0; row < 6; row++)
                        Expanded(
                          child: Row(
                            children: [
                              for (var column = 0; column < 7; column++)
                                Expanded(
                                  child: _buildDay(
                                    context,
                                    pageStart.add(
                                      Duration(days: row * 7 + column),
                                    ),
                                    inMonth:
                                        pageStart
                                            .add(
                                              Duration(days: row * 7 + column),
                                            )
                                            .month ==
                                        pageMonth.month,
                                    enabled: page == _monthPage(widget.month),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _weekdayHeader(BuildContext context) {
    const labels = ['一', '二', '三', '四', '五', '六', '日'];
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      child: Row(
        children: [
          for (final label in labels)
            Expanded(
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: palette.hint,
                  ),
                ),
              ),
            ),
        ],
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
    final background = selected
        ? palette.accent
        : switch (count) {
            >= 5 => palette.accent.withValues(alpha: 0.40),
            >= 3 => palette.accent.withValues(alpha: 0.26),
            >= 1 => palette.accent.withValues(alpha: 0.13),
            _ => scheme.surfaceContainerHighest,
          };
    final labelColor = selected
        ? scheme.onPrimary
        : inMonth
        ? palette.titleText
        : palette.hint;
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
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: enabled ? () => widget.onSelectDate(date) : null,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: selected
                    ? null
                    : today
                    ? Border.all(color: palette.accent, width: 1.5)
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
                        color: selected ? scheme.onPrimary : palette.danger,
                      ),
                    )
                  else if (count > 0)
                    Text(
                      '$count条',
                      style: TextStyle(
                        fontSize: 9,
                        height: 1.2,
                        color: selected
                            ? scheme.onPrimary.withValues(alpha: 0.9)
                            : labelColor.withValues(alpha: 0.8),
                      ),
                    )
                  else if (today)
                    Text(
                      '今天',
                      style: TextStyle(
                        fontSize: 9,
                        height: 1.2,
                        color: selected ? scheme.onPrimary : palette.hint,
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
