import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/colors.dart';

/// 首页的可折叠月历。
///
/// 展开时是整月网格，收起后变成一行一周（周一到周日）的连续日期条。[progress]
/// 为折叠进度（0 展开、1 收起），由首页的滚动位置驱动：网格与一周条始终按展开时
/// 的高度布局，折叠只改变外层裁剪高度和两层的透明度，所以日期格不会被压扁。
///
/// 展开与收起的过渡参考原版：月历略微上移淡出，一周条略微下移淡入，底部保留
/// 「收起日历 / 展开日历」按钮和图例。
class CollapsingCalendar extends StatelessWidget {
  const CollapsingCalendar({
    super.key,
    required this.progress,
    required this.expandedHeight,
    required this.selectedDate,
    required this.month,
    required this.countFor,
    required this.hasExam,
    required this.coursesCompleted,
    required this.hasHomeworkDue,
    required this.isBadged,
    required this.onSelectDate,
    required this.onMonthChanged,
    required this.onToggle,
  });

  /// 折叠进度，0 表示完全展开，1 表示完全收起。
  final ValueListenable<double> progress;

  /// 展开时月历的高度，由首页按可用空间分配。
  final double expandedHeight;

  final DateTime selectedDate;

  /// 当前显示的月份（当地零点所在月）。
  final DateTime month;
  final int Function(DateTime day) countFor;

  /// 当天是否有考试；有考试时日期格右上角显示「考」标记。
  final bool Function(DateTime day) hasExam;
  final bool Function(DateTime day) coursesCompleted;
  final bool Function(DateTime day) hasHomeworkDue;
  final bool Function(DateTime day) isBadged;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<DateTime> onMonthChanged;
  final VoidCallback onToggle;

  /// 收起后一周条的高度。
  static const collapsedHeight = 80.0;

  /// 底部「收起 / 展开日历」按钮的高度。
  static const toggleHeight = 32.0;

  /// 从展开到收起的可滚动距离。
  double get collapseRange => math.max(0, expandedHeight - collapsedHeight);

  /// 展开和收起时整个头部（含按钮）的高度。
  double get maxExtent => expandedHeight + toggleHeight;
  double get minExtent => collapsedHeight + toggleHeight;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final monthView = _MonthView(
      expandedHeight: expandedHeight,
      selectedDate: selectedDate,
      month: month,
      countFor: countFor,
      hasExam: hasExam,
      coursesCompleted: coursesCompleted,
      hasHomeworkDue: hasHomeworkDue,
      isBadged: isBadged,
      onSelectDate: onSelectDate,
      onMonthChanged: onMonthChanged,
    );
    final stripView = _DateStrip(
      selectedDate: selectedDate,
      countFor: countFor,
      hasExam: hasExam,
      coursesCompleted: coursesCompleted,
      hasHomeworkDue: hasHomeworkDue,
      isBadged: isBadged,
      onSelectDate: onSelectDate,
    );
    // 整个日历按展开高度布局，折叠只改外层裁剪高度和这里的透明度 / 位移：
    // 日期格不会被压扁。每个 ValueListenableBuilder 都把日期视图作为 child
    // 传入，滚动过程中只重建这几个轻量的包装层，42 个日期格不参与重建。
    //
    // 日期格高度固定，系统字号调到很大时限制一下缩放，避免两行文字把格子挤爆。
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: SizedBox(
        height: maxExtent,
        width: double.infinity,
        child: ColoredBox(
          color: palette.surface,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: expandedHeight,
                child: ValueListenableBuilder<double>(
                  valueListenable: progress,
                  child: monthView,
                  builder: (context, fraction, child) {
                    // 过半即交接点击与无障碍焦点，两态不会同时响应。
                    final active = fraction < 0.5;
                    return IgnorePointer(
                      ignoring: !active,
                      child: ExcludeSemantics(
                        excluding: !active,
                        child: Opacity(
                          opacity: (1 - fraction * 1.4).clamp(0.0, 1.0),
                          child: Transform.translate(
                            offset: Offset(0, -24 * fraction),
                            child: child,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: collapsedHeight,
                child: ValueListenableBuilder<double>(
                  valueListenable: progress,
                  child: stripView,
                  builder: (context, fraction, child) {
                    final active = fraction >= 0.5;
                    return IgnorePointer(
                      ignoring: !active,
                      child: ExcludeSemantics(
                        excluding: !active,
                        child: Opacity(
                          opacity: ((fraction - 0.35) / 0.65).clamp(0.0, 1.0),
                          child: Transform.translate(
                            offset: Offset(0, 12 * (1 - fraction)),
                            child: child,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              Positioned(
                top: expandedHeight,
                left: 0,
                right: 0,
                height: toggleHeight,
                // 用位移而不是改 Positioned.top：折叠过程只重绘，不重新布局。
                child: ValueListenableBuilder<double>(
                  valueListenable: progress,
                  builder: (context, fraction, _) => Transform.translate(
                    offset: Offset(0, -collapseRange * fraction),
                    child: _ToggleBar(
                      collapsed: fraction >= 0.5,
                      hint: palette.hint,
                      onTap: onToggle,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 底部的「收起日历 / 展开日历」按钮。
class _ToggleBar extends StatelessWidget {
  const _ToggleBar({
    required this.collapsed,
    required this.hint,
    required this.onTap,
  });

  final bool collapsed;
  final Color hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Center(
          child: Text(
            collapsed ? '展开日历' : '收起日历',
            style: TextStyle(fontSize: 12, color: hint),
          ),
        ),
      ),
    );
  }
}

/// 整月网格：周标题 + 左右翻月 + 图例。
class _MonthView extends StatefulWidget {
  const _MonthView({
    required this.expandedHeight,
    required this.selectedDate,
    required this.month,
    required this.countFor,
    required this.hasExam,
    required this.coursesCompleted,
    required this.hasHomeworkDue,
    required this.isBadged,
    required this.onSelectDate,
    required this.onMonthChanged,
  });

  final double expandedHeight;
  final DateTime selectedDate;
  final DateTime month;
  final int Function(DateTime day) countFor;
  final bool Function(DateTime day) hasExam;
  final bool Function(DateTime day) coursesCompleted;
  final bool Function(DateTime day) hasHomeworkDue;
  final bool Function(DateTime day) isBadged;
  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<DateTime> onMonthChanged;

  @override
  State<_MonthView> createState() => _MonthViewState();
}

class _MonthViewState extends State<_MonthView> {
  static const _centerPage = 12000;
  static const _anchor = (year: 2000, month: 1);

  late final PageController _controller = PageController(
    initialPage: _pageOf(widget.month),
  );
  bool _syncing = false;

  static int _pageOf(DateTime month) =>
      _centerPage +
      (month.year - _anchor.year) * 12 +
      (month.month - _anchor.month);

  static DateTime _monthOf(int page) {
    final offset = page - _centerPage;
    final year = _anchor.year + (offset ~/ 12);
    final month = _anchor.month + (offset % 12);
    return DateTime(year + ((month - 1) ~/ 12), ((month - 1) % 12) + 1);
  }

  @override
  void didUpdateWidget(covariant _MonthView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_controller.hasClients) return;
    final target = _pageOf(widget.month);
    if ((_controller.page?.round() ?? target) == target) return;
    _syncing = true;
    _controller
        .animateToPage(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() => _syncing = false);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 翻到新的月份时，把选中日期挪到新月份的同一天（超出月末时取最后一天）。
  void _onPageChanged(int page) {
    if (_syncing) return;
    final month = _monthOf(page);
    if (month.year == widget.month.year && month.month == widget.month.month) {
      return;
    }
    final maxDay = DateUtils.getDaysInMonth(month.year, month.month);
    final day = math.min(widget.selectedDate.day, maxDay);
    widget.onMonthChanged(month);
    widget.onSelectDate(DateTime(month.year, month.month, day));
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return SizedBox(
      height: widget.expandedHeight,
      child: Column(
        children: [
          _weekdayHeader(palette),
          Expanded(
            child: PageView.builder(
              controller: _controller,
              onPageChanged: _onPageChanged,
              itemCount: _centerPage * 2,
              itemBuilder: (context, page) {
                final pageMonth = _monthOf(page);
                return LayoutBuilder(
                  builder: (context, constraints) {
                    final offset = pageMonth.weekday - 1;
                    final start = pageMonth.subtract(Duration(days: offset));
                    final rows =
                        ((offset +
                                DateUtils.getDaysInMonth(
                                  pageMonth.year,
                                  pageMonth.month,
                                )) +
                            6) ~/
                        7;
                    // 正常屏幕按原版 48 高；极端窄高时收缩，避免溢出。
                    final rowHeight = math.min(
                      48.0,
                      constraints.maxHeight / rows,
                    );
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          for (var row = 0; row < rows; row++)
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
                                        child: _buildCell(
                                          context,
                                          start.add(
                                            Duration(days: row * 7 + column),
                                          ),
                                          pageMonth: pageMonth,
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
              '绿色已上完 · 灰 0 · 蓝 1–2 · 黄 3–4 · 橙 5+ 条日程',
              style: TextStyle(fontSize: 11, color: palette.hint),
            ),
          ),
        ],
      ),
    );
  }

  Widget _weekdayHeader(AppPalette palette) {
    const labels = ['一', '二', '三', '四', '五', '六', '日'];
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

  Widget _buildCell(
    BuildContext context,
    DateTime date, {
    required DateTime pageMonth,
  }) {
    return _DayCell(
      date: date,
      count: widget.countFor(date),
      isExam: widget.hasExam(date),
      coursesCompleted: widget.coursesCompleted(date),
      hasHomeworkDue: widget.hasHomeworkDue(date),
      badged: widget.isBadged(date),
      selected: DateUtils.isSameDay(date, widget.selectedDate),
      today: DateUtils.isSameDay(date, DateTime.now()),
      inMonth: date.month == pageMonth.month && date.year == pageMonth.year,
      onTap: () => widget.onSelectDate(date),
    );
  }
}

/// 收起后的一周条：一行七个等宽日期（周一到周日），左右滑动切换上一周 / 下一周。
class _DateStrip extends StatefulWidget {
  const _DateStrip({
    required this.selectedDate,
    required this.countFor,
    required this.hasExam,
    required this.coursesCompleted,
    required this.hasHomeworkDue,
    required this.isBadged,
    required this.onSelectDate,
  });

  final DateTime selectedDate;
  final int Function(DateTime day) countFor;
  final bool Function(DateTime day) hasExam;
  final bool Function(DateTime day) coursesCompleted;
  final bool Function(DateTime day) hasHomeworkDue;
  final bool Function(DateTime day) isBadged;
  final ValueChanged<DateTime> onSelectDate;

  @override
  State<_DateStrip> createState() => _DateStripState();
}

class _DateStripState extends State<_DateStrip> {
  static const _centerPage = 12000;

  /// 2000-01-03 是周一，按周翻页时每页天然对齐周一到周日。
  static final _anchor = DateTime(2000, 1, 3);
  static const _daysPerPage = 7;

  late final PageController _controller = PageController(
    initialPage: _pageOf(widget.selectedDate),
  );
  bool _syncing = false;

  static int _pageOf(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    final diff = day.difference(_anchor).inDays;
    return _centerPage + (diff / _daysPerPage).floor();
  }

  static DateTime _startOf(int page) =>
      _anchor.add(Duration(days: (page - _centerPage) * _daysPerPage));

  @override
  void didUpdateWidget(covariant _DateStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_controller.hasClients) return;
    final target = _pageOf(widget.selectedDate);
    if ((_controller.page?.round() ?? target) == target) return;
    _syncing = true;
    _controller
        .animateToPage(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() => _syncing = false);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 滑到新的星期时，选中日期跟着落在同一星期几，收起状态下始终可见。
  void _onPageChanged(int page) {
    if (_syncing) return;
    final start = _startOf(page);
    final date = start.add(Duration(days: widget.selectedDate.weekday - 1));
    if (DateUtils.isSameDay(date, widget.selectedDate)) return;
    widget.onSelectDate(date);
  }

  @override
  Widget build(BuildContext context) {
    return PageView.builder(
      controller: _controller,
      onPageChanged: _onPageChanged,
      itemCount: _centerPage * 2,
      itemBuilder: (context, page) {
        final start = _startOf(page);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var day = 0; day < _daysPerPage; day++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: day == _daysPerPage - 1 ? 0 : 4,
                    ),
                    child: _DayCell(
                      date: start.add(Duration(days: day)),
                      count: widget.countFor(start.add(Duration(days: day))),
                      isExam: widget.hasExam(start.add(Duration(days: day))),
                      coursesCompleted: widget.coursesCompleted(
                        start.add(Duration(days: day)),
                      ),
                      hasHomeworkDue: widget.hasHomeworkDue(
                        start.add(Duration(days: day)),
                      ),
                      badged: widget.isBadged(start.add(Duration(days: day))),
                      selected: DateUtils.isSameDay(
                        start.add(Duration(days: day)),
                        widget.selectedDate,
                      ),
                      today: DateUtils.isSameDay(
                        start.add(Duration(days: day)),
                        DateTime.now(),
                      ),
                      inMonth: true,
                      onTap: () =>
                          widget.onSelectDate(start.add(Duration(days: day))),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// 单个日期格：课程全部结束后标绿，其他日期按日程条数分档；
/// 未完成待办显示红色作业标记，尚未结束的考试显示「考」角标。
class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.count,
    required this.isExam,
    required this.coursesCompleted,
    required this.hasHomeworkDue,
    required this.badged,
    required this.selected,
    required this.today,
    required this.inMonth,
    required this.onTap,
  });

  final DateTime date;
  final int count;
  final bool isExam;
  final bool coursesCompleted;
  final bool hasHomeworkDue;
  final bool badged;
  final bool selected;
  final bool today;
  final bool inMonth;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final dark = palette.isDark;
    // 与原版 SmartCalendar 一致：0 条灰、1–2 条淡靛蓝、3–4 条浅黄、5 条以上橙。
    // 底色由主题强调色/提醒色与卡片底色混合派生，深浅模式都保持文字对比度。
    // 今天与选中只用边框区分，不覆盖忙碌底色。
    final background = coursesCompleted
        ? Color.alphaBlend(
            const Color(0xFF43A047).withValues(alpha: dark ? 0.42 : 0.20),
            palette.surface,
          )
        : switch (count) {
            >= 5 => Color.alphaBlend(
              palette.warning.withValues(alpha: dark ? 0.44 : 0.32),
              palette.surface,
            ),
            >= 3 => Color.alphaBlend(
              palette.warning.withValues(alpha: dark ? 0.28 : 0.17),
              palette.surface,
            ),
            >= 1 => Color.alphaBlend(
              palette.accent.withValues(alpha: dark ? 0.34 : 0.16),
              palette.surface,
            ),
            _ => palette.rowDivider,
          };
    final labelColor = inMonth ? palette.titleText : palette.hint;
    return Semantics(
      label:
          '${date.year}年${date.month}月${date.day}日，$count条日程'
          '${isExam ? '，有考试' : ''}'
          '${coursesCompleted ? '，课程已结束' : ''}'
          '${hasHomeworkDue ? '，有待完成作业' : ''}'
          '${today ? '，今天' : ''}${selected ? '，已选中' : ''}'
          '${badged ? '，有更新' : ''}',
      button: true,
      selected: selected,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: selected
                  ? Border.all(color: palette.accent, width: 2)
                  : today
                  ? Border.all(color: palette.accent.withValues(alpha: 0.55))
                  : null,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '${date.day}',
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.1,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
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
                if (isExam)
                  const Positioned(top: 3, right: 3, child: _ExamBadge()),
                if (hasHomeworkDue)
                  Positioned(
                    bottom: 2,
                    right: 2,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: palette.danger,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '作业',
                        style: TextStyle(
                          fontSize: 8,
                          height: 1.1,
                          fontWeight: FontWeight.w700,
                          color: palette.surface,
                        ),
                      ),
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

/// 日期格右上角的考试角标。
class _ExamBadge extends StatelessWidget {
  const _ExamBadge();

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 2.5, vertical: 0.5),
      decoration: BoxDecoration(
        color: palette.danger,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        '考',
        style: TextStyle(
          fontSize: 8,
          height: 1.15,
          fontWeight: FontWeight.w700,
          color: palette.surface,
        ),
      ),
    );
  }
}
