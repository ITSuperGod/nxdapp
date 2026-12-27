import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/navigation/app_navigation.dart';
import '../../core/colors.dart';
import '../../core/layout/adaptive_card_grid.dart';
import '../../core/ui/study_card.dart';
import 'labor_score_controller.dart';
import 'labor_score_models.dart';

/// 劳动小程序自己的配色：标题图标用绿色。
const kLaborColor = Color(0xFF00B42A);

/// 学习页的「劳动积分」卡片：官方核算的总积分 + 确认状态 + 核算日期，
/// 下面四个分项（理论 / 生活 / 服务 / 专业），整卡可点进详情页。
///
/// 未绑定门户 / 从未拉到数据时只显示一行提示，不撑出空表格。
class LaborScoreCard extends StatefulWidget {
  const LaborScoreCard({super.key, this.controller});

  /// 宿主可注入独立状态，默认与劳动积分详情共用实例。
  final LaborScoreController? controller;

  @override
  State<LaborScoreCard> createState() => _LaborScoreCardState();
}

class _LaborScoreCardState extends State<LaborScoreCard> {
  late final _controller = widget.controller ?? LaborScoreController.instance;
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
        final score = c.score;
        final error = c.error;

        final Widget body;
        if (!c.portalBound) {
          body = StudyCardPlaceholder(
            text: '请先绑定统一门户',
            action: '去绑定',
            onTap: () => AppNavigation.push(context, '/portal-bind'),
          );
        } else if (score == null) {
          body = StudyCardPlaceholder(
            text: c.loading ? '正在获取劳动积分…' : (error ?? '暂无数据'),
            action: c.loading ? null : '重试',
            onTap: c.refresh,
            isError: !c.loading && error != null,
          );
        } else {
          body = _ScoreBody(score: score);
        }

        return StudyCardShell(
          onTap: score == null
              ? null
              : () => AppNavigation.push(context, '/apps/labor-score'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const StudyCardHeader(
                icon: Icons.volunteer_activism_outlined,
                color: kLaborColor,
                title: '劳动教育系统',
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
  const _ScoreBody({required this.score});

  final LaborScore score;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final r = score.official;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        if (r == null)
          Text(
            '平台尚未生成你的劳动积分核算结果',
            style: TextStyle(fontSize: 13, color: palette.hint),
          )
        else ...[
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: r.total.isEmpty ? '--' : r.total,
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        color: palette.titleText,
                        height: 1.1,
                      ),
                    ),
                    TextSpan(
                      text: ' 分',
                      style: TextStyle(fontSize: 13, color: palette.labelText),
                    ),
                  ],
                ),
              ),
              // 「未确认」是常态（确认由学生在平台上手动点），标出来只会让人
              // 以为哪里出了问题，所以只在已确认时给个标签。
              if (r.isConfirmed) ...[
                StudyCardTag(text: '已确认', color: palette.success),
              ],
              if (r.updatedAt.isNotEmpty) ...[
                Text(
                  '核算于 ${r.updatedShort}',
                  style: TextStyle(fontSize: 11, color: palette.hint),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: palette.rowDivider),
          const SizedBox(height: 10),
          AdaptiveCardGrid(
            maxColumns: 4,
            minItemWidth: MediaQuery.textScalerOf(context).scale(48),
            children: [
              _Stat(label: '理论', value: r.theory),
              _Stat(label: '生活', value: r.life),
              _Stat(label: '服务', value: r.service),
              _Stat(label: '专业', value: r.majorTotal),
            ],
          ),
        ],
        const StudyCardActionRow(label: '查看明细'),
      ],
    );
  }
}

/// 分项：数值在上，标签在下，居中。
class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      children: [
        Text(
          value.isEmpty ? '--' : value,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: palette.titleText,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 3),
        Text(label, style: TextStyle(fontSize: 11, color: palette.labelText)),
      ],
    );
  }
}

/// 刷新图标按钮，加载中原位换成小转圈，占位尺寸不变。
