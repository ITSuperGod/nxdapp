import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/colors.dart';
import 'academic_controller.dart';
import 'academic_models.dart';
import 'academic_rank_history.dart';

/// 学习页学业概览卡片内的「专业排名趋势」区块。
///
/// 排名没有官方历史接口，数据来自每次成功更新学业概览时留下的本地快照。
/// 标题栏提供显示开关（本地持久化）与更新按钮；只有一个有效名次、没有有效
/// 名次或名次不是数字时只给出文字说明，不绘制假折线。
class AcademicRankTrendCard extends StatelessWidget {
  const AcademicRankTrendCard({super.key, required this.controller});

  final AcademicController controller;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final summary = c.summary;
        if (summary == null) return const SizedBox.shrink();
        final show = c.showRankTrend;
        final snapshots = c.rankSnapshots;
        final valid = [
          for (final item in snapshots)
            if (item.majorRankValue != null) item,
        ];
        final loading = c.loading;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 2),
              child: Divider(height: 1, color: palette.rowDivider),
            ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '专业排名趋势',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: palette.titleText,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _changeText(valid) ?? '每次更新学业概览自动记录',
                        style: TextStyle(fontSize: 11, color: palette.hint),
                      ),
                    ],
                  ),
                ),
                Tooltip(
                  message: '更新排名数据',
                  child: SizedBox(
                    width: 36,
                    height: 36,
                    child: loading
                        ? const Center(
                            child: SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : IconButton(
                            padding: EdgeInsets.zero,
                            iconSize: 19,
                            color: palette.accent,
                            icon: const Icon(Icons.refresh),
                            onPressed: c.refresh,
                          ),
                  ),
                ),
                Tooltip(
                  message: show ? '隐藏排名趋势' : '显示排名趋势',
                  child: Switch.adaptive(
                    value: show,
                    onChanged: c.setShowRankTrend,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ),
            if (show) ...[
              const SizedBox(height: 4),
              _RankContent(
                summary: summary,
                valid: valid,
                snapshotCount: snapshots.length,
              ),
            ],
          ],
        );
      },
    );
  }

  static String? _changeText(List<AcademicRankSnapshot> valid) {
    if (valid.length < 2) return null;
    final previous = valid[valid.length - 2].majorRankValue!;
    final current = valid.last.majorRankValue!;
    final improved = previous - current;
    if (improved > 0) return '较上次上升 $improved 名';
    if (improved < 0) return '较上次下降 ${-improved} 名';
    return '与上次持平';
  }
}

class _RankContent extends StatelessWidget {
  const _RankContent({
    required this.summary,
    required this.valid,
    required this.snapshotCount,
  });

  final AcademicSummary summary;
  final List<AcademicRankSnapshot> valid;
  final int snapshotCount;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final current = [
      '专业排名 ${summary.majorRank.isEmpty ? '--' : summary.majorRank}',
      '班级排名 ${summary.classRank.isEmpty ? '--' : summary.classRank}',
    ].join(' · ');

    final Widget chart;
    if (valid.length >= 2) {
      chart = _RankLineChart(points: valid);
    } else if (valid.length == 1) {
      chart = _Hint(
        text:
            '已记录 ${valid.first.date} 的专业排名：第 ${valid.first.majorRankValue} 名，'
            '继续更新收集到至少两天的记录后显示趋势折线',
      );
    } else if (snapshotCount > 0) {
      chart = const _Hint(text: '已有记录里的专业排名不是有效名次，暂不绘制趋势');
    } else {
      chart = const _Hint(text: '暂无排名记录，每次更新学业概览后自动记录当天排名');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 4),
        Text(
          current,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: palette.labelText,
          ),
        ),
        const SizedBox(height: 4),
        chart,
      ],
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, color: palette.hint, height: 1.45),
      ),
    );
  }
}

class _RankLineChart extends StatelessWidget {
  const _RankLineChart({required this.points});

  /// 有效的专业排名快照，按日期升序，至少两条。
  final List<AcademicRankSnapshot> points;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = palette.accent;
    // 名次数值越小越靠前，所以把名次取负作为纵轴坐标，折线向上即排名上升。
    final ranks = [for (final p in points) p.majorRankValue!];
    final minRank = ranks.reduce((a, b) => a < b ? a : b);
    final maxRank = ranks.reduce((a, b) => a > b ? a : b);
    final span = maxRank - minRank;
    final pad = span == 0 ? 1.0 : span * 0.2;
    final minY = -(maxRank + pad);
    final maxY = -(minRank - pad);
    final spots = [
      for (var i = 0; i < points.length; i++)
        FlSpot(i.toDouble(), -points[i].majorRankValue!.toDouble()),
    ];
    final bottomInterval = points.length <= 4
        ? 1.0
        : (points.length / 4).ceilToDouble();
    final leftInterval = span <= 4 ? 1.0 : (span / 4).ceilToDouble();

    return SizedBox(
      height: 156,
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: LineChart(
          LineChartData(
            minX: -0.2,
            maxX: (points.length - 1).toDouble() + 0.2,
            minY: minY,
            maxY: maxY,
            clipData: const FlClipData.all(),
            gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: leftInterval,
              getDrawingHorizontalLine: (_) =>
                  FlLine(color: palette.rowDivider, strokeWidth: 1),
            ),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 34,
                  interval: leftInterval,
                  getTitlesWidget: (value, meta) {
                    final rank = -value;
                    if ((rank - rank.round()).abs() > 0.05 || rank < 1) {
                      return const SizedBox.shrink();
                    }
                    return SideTitleWidget(
                      meta: meta,
                      child: Text(
                        '${rank.round()}',
                        style: TextStyle(fontSize: 10, color: palette.hint),
                      ),
                    );
                  },
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 22,
                  interval: bottomInterval,
                  minIncluded: true,
                  maxIncluded: true,
                  getTitlesWidget: (value, meta) {
                    final index = value.round();
                    if ((value - index).abs() > 0.05 ||
                        index < 0 ||
                        index >= points.length) {
                      return const SizedBox.shrink();
                    }
                    final date = points[index].date;
                    final label = date.length >= 10 ? date.substring(5) : date;
                    return SideTitleWidget(
                      meta: meta,
                      child: Text(
                        label,
                        style: TextStyle(fontSize: 10, color: palette.hint),
                      ),
                    );
                  },
                ),
              ),
            ),
            lineBarsData: [
              LineChartBarData(
                spots: spots,
                color: accent,
                barWidth: 2,
                isCurved: false,
                dotData: FlDotData(
                  getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                    radius: 2.8,
                    color: palette.surface,
                    strokeWidth: 1.6,
                    strokeColor: accent,
                  ),
                ),
                belowBarData: BarAreaData(
                  show: true,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      accent.withValues(alpha: 0.16),
                      accent.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ],
            lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                fitInsideHorizontally: true,
                fitInsideVertically: true,
                getTooltipColor: (_) => palette.isDark
                    ? Color.lerp(palette.titleText, Colors.black, 0.75)!
                    : palette.titleText,
                getTooltipItems: (touched) => [
                  for (final spot in touched)
                    LineTooltipItem(
                      '${points[spot.spotIndex].date}\n'
                      '专业排名 第 ${points[spot.spotIndex].majorRankValue} 名',
                      const TextStyle(color: Colors.white, fontSize: 11),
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
