import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/navigation/app_navigation.dart';
import '../../core/colors.dart';
import '../../core/layout/adaptive_card_grid.dart';
import '../../core/ui/study_card.dart';
import 'score_controller.dart';
import 'score_models.dart';

const kScoreColor = Color(0xFF7C4DFF);

/// 学习页的成绩查询卡片：展示最近学期概况，点击进入全部成绩。
class ScoreCard extends StatefulWidget {
  const ScoreCard({super.key, this.controller});

  /// 宿主可注入独立状态，默认与成绩详情共用实例。
  final ScoreController? controller;

  @override
  State<ScoreCard> createState() => _ScoreCardState();
}

class _ScoreCardState extends State<ScoreCard> {
  late final _controller = widget.controller ?? ScoreController.instance;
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
        final c = _controller;
        final report = c.report;
        final latest = report?.latestTerm;
        final summary = report?.summaryFor(latest);
        final Widget body;
        if (!c.portalBound) {
          body = StudyCardPlaceholder(
            text: '请先绑定统一门户',
            action: '去绑定',
            onTap: () => AppNavigation.push(context, '/portal-bind'),
          );
        } else if (report == null) {
          body = StudyCardPlaceholder(
            text: c.loading ? '正在获取成绩…' : (c.error ?? '暂无成绩数据'),
            action: c.loading ? null : '重试',
            onTap: c.refresh,
            isError: !c.loading && c.error != null,
          );
        } else {
          body = _ScoreBody(term: latest, summary: summary!);
        }

        return StudyCardShell(
          onTap: c.portalBound
              ? () => AppNavigation.push(context, '/apps/scores')
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const StudyCardHeader(
                icon: Icons.assessment_outlined,
                color: kScoreColor,
                title: '成绩查询',
              ),
              Padding(padding: const EdgeInsets.only(right: 8), child: body),
            ],
          ),
        );
      },
    );
  }
}

class _ScoreBody extends StatelessWidget {
  const _ScoreBody({required this.term, required this.summary});

  final String? term;
  final ScoreTermSummary summary;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(
              term ?? '全部成绩',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: palette.titleText,
              ),
            ),
            Text(
              '${summary.total} 门',
              style: TextStyle(fontSize: 12, color: palette.hint),
            ),
          ],
        ),
        const SizedBox(height: 12),
        AdaptiveCardGrid(
          maxColumns: 3,
          minItemWidth: MediaQuery.textScalerOf(context).scale(68),
          children: [
            _Metric(label: '平均分', value: _average(summary)),
            _Metric(label: '通过', value: '${summary.passed} 门'),
            _Metric(label: '学分', value: summary.creditsText),
          ],
        ),
        const StudyCardActionRow(label: '查看全部成绩'),
      ],
    );
  }

  static String _average(ScoreTermSummary summary) {
    final value = summary.averageScore;
    return value == null ? '--' : value.toStringAsFixed(1);
  }
}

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
            value,
            style: TextStyle(
              fontSize: 18,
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
