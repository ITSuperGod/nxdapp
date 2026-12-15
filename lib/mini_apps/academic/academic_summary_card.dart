import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/navigation/app_navigation.dart';
import '../../core/colors.dart';
import '../../core/layout/adaptive_card_grid.dart';
import '../../core/ui/study_card.dart';
import 'academic_controller.dart';
import 'academic_models.dart';
import 'academic_rank_card.dart';

/// 学习页的「学业概览」卡片：顶部标题，中间三个主要指标
/// （平均绩点 / GPA / 平均分），然后是学分进度条、四项次要指标，
/// 下方接「专业排名趋势」区块与「学分分类 / 培养计划」快捷入口。
///
/// 未绑定门户 / 从未拉到数据时只显示一行提示，不撑出空表格。
class AcademicSummaryCard extends StatefulWidget {
  const AcademicSummaryCard({super.key, this.controller});

  /// 宿主可注入独立状态，默认使用学习页共享实例。
  final AcademicController? controller;

  @override
  State<AcademicSummaryCard> createState() => _AcademicSummaryCardState();
}

class _AcademicSummaryCardState extends State<AcademicSummaryCard> {
  late final _controller = widget.controller ?? AcademicController.instance;
  bool _cacheLoadRequested = false;
  bool _startRequested = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_startRequested) return;
    if (AppNavigation.isVisibleOf(context)) {
      _startRequested = true;
      _cacheLoadRequested = true;
      unawaited(_controller.ensureStarted());
    } else if (!_cacheLoadRequested) {
      _cacheLoadRequested = true;
      unawaited(_controller.ensureCacheLoaded());
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final palette = AppPalette.of(context);
        final c = _controller;
        final summary = c.summary;
        final error = c.error;

        final Widget body;
        if (!c.portalBound) {
          body = StudyCardPlaceholder(
            text: '请先绑定统一门户',
            action: '去绑定',
            onTap: () => AppNavigation.push(context, '/portal-bind'),
          );
        } else if (summary == null) {
          body = StudyCardPlaceholder(
            text: c.loading ? '正在获取学业数据…' : (error ?? '暂无数据'),
            action: c.loading ? null : '重试',
            onTap: c.refresh,
            isError: !c.loading && error != null,
          );
        } else {
          body = AcademicSummaryBody(summary: summary);
        }

        return StudyCardShell(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const StudyCardHeader(
                icon: Icons.school_outlined,
                color: kAcademicAccent,
                title: '学业概览',
              ),
              Padding(padding: const EdgeInsets.only(right: 8), child: body),
              if (c.portalBound) ...[
                const SizedBox(height: 14),
                Divider(
                  height: 1,
                  color: palette.divider.withValues(alpha: 0.6),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _QuickEntry(
                        icon: Icons.donut_large_outlined,
                        label: '学分分类',
                        onTap: () => AppNavigation.push(
                          context,
                          '/apps/credit-categories',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _QuickEntry(
                        icon: Icons.menu_book_outlined,
                        label: '培养计划',
                        onTap: () =>
                            AppNavigation.push(context, '/apps/academic-plan'),
                      ),
                    ),
                  ],
                ),
              ],
              if (c.portalBound && summary != null)
                AcademicRankTrendCard(controller: c),
            ],
          ),
        );
      },
    );
  }
}

/// 学业模块的强调色（图标与快捷入口）。
const kAcademicAccent = Color(0xFF0082EF);

class _QuickEntry extends StatelessWidget {
  const _QuickEntry({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Material(
      color: palette.accent.withValues(alpha: palette.isDark ? 0.16 : 0.08),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 17, color: palette.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: palette.titleText,
                  ),
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: palette.chevron),
            ],
          ),
        ),
      ),
    );
  }
}

/// 有数据时的卡片主体，公开仅为方便 widget 测试直接渲染。
@visibleForTesting
class AcademicSummaryBody extends StatelessWidget {
  /// 用一条学业概览数据构造。
  const AcademicSummaryBody({super.key, required this.summary});

  final AcademicSummary summary;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final s = summary;
    // 永远是确定值：新生数据全空 / 全 0 时为 0，不能传 null 让进度条无限转圈。
    final progress = s.creditProgressRatio;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        AdaptiveCardGrid(
          maxColumns: 3,
          minItemWidth: MediaQuery.textScalerOf(context).scale(70),
          children: [
            _Metric(label: '平均绩点', value: s.averageGradePoint),
            _Metric(label: 'GPA', value: s.gpa),
            _Metric(label: '平均分', value: s.averageScore),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(
              '学分进度',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: palette.labelText,
              ),
            ),
            Text(
              '已获 ${_orDash(s.earnedCredits)} / 应修 ${_orDash(s.requiredCredits)}'
              '　${s.creditProgressText}',
              style: TextStyle(fontSize: 12, color: palette.labelText),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 7,
            backgroundColor: palette.rowDivider,
            color: palette.accent,
          ),
        ),
        const SizedBox(height: 14),
        Divider(height: 1, color: palette.rowDivider),
        const SizedBox(height: 12),
        AdaptiveCardGrid(
          maxColumns: 2,
          minItemWidth: MediaQuery.textScalerOf(context).scale(110),
          children: [
            _Stat(label: '班级排名', value: s.classRank),
            _Stat(label: '专业排名', value: s.majorRank),
            _Stat(label: '课程通过率', value: s.passRateText),
            _Stat(label: '学分加权平均分', value: s.weightedAverageScore),
          ],
        ),
      ],
    );
  }

  static String _orDash(String v) => v.isEmpty ? '--' : v;
}

/// 大号主要指标：带浅底的小块，数值在上，标签在下。
class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: palette.rowDivider.withValues(
          alpha: palette.isDark ? 0.55 : 0.7,
        ),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value.isEmpty ? '--' : value,
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w700,
              color: palette.titleText,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 3),
          Text(label, style: TextStyle(fontSize: 11, color: palette.labelText)),
        ],
      ),
    );
  }
}

/// 次要指标纵向展示，长标签与完整排名不争抢同一行。
class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: palette.labelText)),
        const SizedBox(height: 3),
        Text(
          value.isEmpty ? '--' : value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: palette.titleText,
          ),
        ),
      ],
    );
  }
}
