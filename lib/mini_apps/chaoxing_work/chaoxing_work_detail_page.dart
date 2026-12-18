import 'package:flutter/material.dart';

import '../../core/colors.dart';
import 'chaoxing_work_models.dart';
import 'chaoxing_work_parser.dart';

/// 学习通作业原生详情页：展示从只读详情页解析出的标题、课程、时间与说明。
class ChaoxingWorkDetailPage extends StatelessWidget {
  const ChaoxingWorkDetailPage({super.key, required this.item});

  final ChaoxingWorkItem item;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final now = DateTime.now().toUtc();
    final due = item.displayDueAt;
    final overdue = item.closed || (due != null && !due.isAfter(now));
    final status = item.displayStatus;
    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(title: const Text('作业详情')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
        children: [
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _Tag(
                      label: overdue ? '已截止' : status,
                      color: overdue ? palette.danger : palette.accent,
                    ),
                    if (item.displayCourse.isNotEmpty)
                      _Tag(label: item.displayCourse, color: palette.labelText),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  item.displayTitle,
                  style: TextStyle(
                    fontSize: 18,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: palette.titleText,
                  ),
                ),
                if (due != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    decoration: BoxDecoration(
                      color: (overdue ? palette.danger : palette.accent)
                          .withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          overdue
                              ? Icons.event_busy_rounded
                              : Icons.schedule_rounded,
                          size: 19,
                          color: overdue ? palette.danger : palette.accent,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.hasAbsoluteDeadline ? '截止时间' : '预计截止时间',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: palette.labelText,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                formatChaoxingBeijingTime(due),
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: palette.titleText,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                overdue
                                    ? '已截止'
                                    : chaoxingRelativeDeadlineLabel(due, now),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: overdue
                                      ? palette.danger
                                      : palette.accent,
                                ),
                              ),
                              if (!item.hasAbsoluteDeadline ||
                                  item.detail?.yearInferred == true) ...[
                                const SizedBox(height: 4),
                                Text(
                                  !item.hasAbsoluteDeadline
                                      ? '根据作业列表的剩余时间估算，点击获取详情可核对精确时间。'
                                      : '详情页未写年份，已按当前日期推断。',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    height: 1.45,
                                    color: palette.hint,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                _InfoRow(
                  icon: Icons.play_circle_outline_rounded,
                  label: '作答时间',
                  value: item.displayStartsAt == null
                      ? '未解析到开始时间'
                      : formatChaoxingBeijingTime(item.displayStartsAt!),
                ),
                if (item.fullScore != null)
                  _InfoRow(
                    icon: Icons.grade_outlined,
                    label: '作业满分',
                    value: '${_formatScore(item.fullScore!)} 分',
                  ),
                if (item.detailError != null) ...[
                  const SizedBox(height: 8),
                  _Notice(
                    icon: Icons.warning_amber_rounded,
                    color: palette.warning,
                    text: '详情未完整获取：${item.detailError}',
                  ),
                ],
                if (item.detail == null && item.detailError == null) ...[
                  const SizedBox(height: 8),
                  _Notice(
                    icon: Icons.info_outline_rounded,
                    color: palette.accent,
                    text: '该作业未提供可读取的详情链接，仅显示列表中的信息。',
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.description_outlined,
                      size: 19,
                      color: palette.accent,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '作业要求与详情',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (item.summary.trim().isEmpty)
                  Text(
                    '暂未解析到更多作业说明，可返回列表下拉刷新后重试。',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.6,
                      color: palette.hint,
                    ),
                  )
                else
                  SelectableText(
                    item.summary.trim(),
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.65,
                      color: palette.titleText,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '以上信息解析自学习通只读页面，仅供本人查看；如需作答或提交，请前往学习通官方客户端或网页。',
            style: TextStyle(fontSize: 12, height: 1.5, color: palette.hint),
          ),
        ],
      ),
    );
  }
}

String _formatScore(double value) {
  if (value == value.roundToDouble()) return value.round().toString();
  return value.toStringAsFixed(1);
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.divider),
      ),
      child: child,
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: palette.hint),
          const SizedBox(width: 8),
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(fontSize: 13, color: palette.labelText),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontSize: 13, color: palette.titleText),
            ),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: palette.titleText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
