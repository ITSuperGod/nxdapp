import 'package:flutter/material.dart';

import '../../core/colors.dart';
import '../../core/credit_format.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/time_format.dart';
import 'credit_categories_controller.dart';
import 'credit_categories_models.dart';

/// 学分分类详情页：本人培养方案下各类别的已获学分、毕业要求与差额。
class CreditCategoriesPage extends StatefulWidget {
  const CreditCategoriesPage({super.key, this.controller});

  /// 可注入独立状态；默认使用全局实例。
  final CreditCategoriesController? controller;

  @override
  State<CreditCategoriesPage> createState() => _CreditCategoriesPageState();
}

class _CreditCategoriesPageState extends State<CreditCategoriesPage> {
  late final _controller =
      widget.controller ?? CreditCategoriesController.instance;

  @override
  void initState() {
    super.initState();
    _controller.ensureStarted();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(title: const Text('学分分类')),
      body: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          final c = _controller;
          final overview = c.overview;
          final categories = overview?.categories ?? const <CreditCategory>[];
          return ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              _StatusHeader(controller: c),
              if (overview != null) ...[
                const SizedBox(height: 12),
                if (categories.isEmpty)
                  const _Card(child: _Hint('培养方案暂未返回学分分类'))
                else
                  for (var i = 0; i < categories.length; i++) ...[
                    if (i > 0) const SizedBox(height: 12),
                    _Card(child: _CategoryBlock(category: categories[i])),
                  ],
              ],
            ],
          );
        },
      ),
    );
  }
}

class _StatusHeader extends StatelessWidget {
  const _StatusHeader({required this.controller});

  final CreditCategoriesController controller;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final c = controller;
    final overview = c.overview;
    final errorColor = Theme.of(context).colorScheme.error;

    if (!c.portalBound) {
      return _Card(
        child: _Placeholder(
          icon: Icons.link_off,
          title: '未绑定统一门户',
          subtitle: '学分分类查询需要门户身份，请先到「我的 → 绑定统一门户」完成绑定。',
          onTap: () => AppNavigation.push(context, '/portal-bind'),
        ),
      );
    }
    if (overview == null) {
      return _Card(
        child: _Placeholder(
          icon: Icons.donut_large_outlined,
          title: c.loading ? '正在获取学分分类…' : '暂无数据',
          subtitle: c.error ?? '数据来自教务学业监测统计。',
          isError: !c.loading && c.error != null,
          onTap: c.loading ? null : c.refresh,
          action: c.loading ? null : '重试',
        ),
      );
    }

    final title = overview.planName.isEmpty ? '本人培养方案' : overview.planName;
    return _Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: palette.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.donut_large_outlined,
                    color: palette.accent,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: palette.titleText,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        c.error ?? '更新于 ${formatFullTime(overview.fetchedAt)}',
                        style: TextStyle(
                          fontSize: 11,
                          color: c.error != null ? errorColor : palette.hint,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 40,
                  height: 40,
                  child: c.manualRefreshing
                      ? const Center(
                          child: SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : IconButton(
                          tooltip: '刷新学分分类',
                          icon: const Icon(Icons.refresh),
                          color: palette.accent,
                          onPressed: c.refresh,
                        ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: formatCreditValue(overview.earnedCredits),
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w700,
                                color: overview.isMet
                                    ? palette.success
                                    : palette.titleText,
                                height: 1.1,
                              ),
                            ),
                            TextSpan(
                              text: ' 学分已获',
                              style: TextStyle(
                                fontSize: 13,
                                color: palette.labelText,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _GapTag(overview: overview),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '毕业要求 '
                    '${overview.requiredCredits == null ? '--' : formatCreditValue(overview.requiredCredits!)}'
                    ' 学分',
                    style: TextStyle(fontSize: 13, color: palette.labelText),
                  ),
                  if (overview.outOfProgramCredits case final out?
                      when out > 0) ...[
                    const SizedBox(height: 3),
                    Text(
                      '方案外已获 ${formatCreditValue(out)} 学分（不计入方案要求）',
                      style: TextStyle(fontSize: 11, color: palette.hint),
                    ),
                  ],
                  const SizedBox(height: 10),
                  _ProgressBar(
                    value: overview.progress,
                    color: overview.isMet
                        ? palette.success
                        : (overview.requiredCredits ?? 0) > 0
                        ? palette.danger
                        : palette.accent,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '仅供参考，以毕业审查结果为准'
                    '${overview.calculatedTime.isEmpty ? '' : ' · 统计时间 ${overview.calculatedTime}'}',
                    style: TextStyle(
                      fontSize: 11,
                      color: palette.hint,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GapTag extends StatelessWidget {
  const _GapTag({required this.overview});

  final CreditCategoriesOverview overview;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final required = overview.requiredCredits;
    final String text;
    final Color color;
    if (overview.isMet) {
      text = '已达标';
      color = palette.success;
    } else if (required == null || required <= 0) {
      text = '无硬性要求';
      color = palette.hint;
    } else {
      text = '还差 ${formatCreditValue(overview.gap)} 学分';
      color = palette.danger;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.value, required this.color});

  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: value,
        minHeight: 7,
        backgroundColor: palette.rowDivider,
        color: color,
      ),
    );
  }
}

/// 一个学分要求节点；有子类或课程时可展开查看明细。
class _CategoryBlock extends StatefulWidget {
  const _CategoryBlock({required this.category, this.depth = 0});

  final CreditCategory category;
  final int depth;

  @override
  State<_CategoryBlock> createState() => _CategoryBlockState();
}

class _CategoryBlockState extends State<_CategoryBlock> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final category = widget.category;
    final depth = widget.depth;
    final left = 16.0 + (depth * 12);
    final details = category.hasDetails;
    final categoryColor = category.isMet
        ? palette.success
        : category.isUnmet
        ? palette.danger
        : palette.titleText;
    final progressColor = category.isMet
        ? palette.success
        : category.isUnmet
        ? palette.danger
        : palette.accent;

    final Widget header = InkWell(
      onTap: details ? () => setState(() => _expanded = !_expanded) : null,
      child: Padding(
        padding: EdgeInsets.fromLTRB(left, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    category.name,
                    style: TextStyle(
                      fontSize: depth == 0 ? 15 : 14,
                      fontWeight: FontWeight.w600,
                      color: categoryColor,
                    ),
                  ),
                ),
                if (category.isMet) ...[
                  const SizedBox(width: 8),
                  _MiniTag(text: '已达标', color: palette.success),
                ],
                if (details) ...[
                  const SizedBox(width: 4),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 20,
                    color: palette.chevron,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 7),
            Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                _InlineStat(
                  label: '已获',
                  value: '${category.earnedText} 学分',
                  valueColor: category.isMet
                      ? palette.success
                      : palette.titleText,
                ),
                _InlineStat(
                  label: '毕业要求',
                  value: '${category.requiredText} 学分',
                  valueColor: palette.titleText,
                ),
                _InlineStat(
                  label: '差距',
                  value: category.gapText,
                  valueColor: category.isMet
                      ? palette.success
                      : category.isUnmet
                      ? palette.danger
                      : palette.hint,
                ),
              ],
            ),
            const SizedBox(height: 8),
            _ProgressBar(value: category.progress, color: progressColor),
          ],
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        if (_expanded) ...[
          for (final child in category.children) ...[
            Divider(height: 1, indent: left, color: palette.rowDivider),
            _CategoryBlock(category: child, depth: depth + 1),
          ],
          for (final course in category.courses) ...[
            Divider(height: 1, indent: left, color: palette.rowDivider),
            _CourseRow(course: course, depth: depth + 1),
          ],
        ],
      ],
    );
  }
}

class _InlineStat extends StatelessWidget {
  const _InlineStat({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label ',
            style: TextStyle(fontSize: 12, color: palette.hint),
          ),
          TextSpan(
            text: value,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _CourseRow extends StatelessWidget {
  const _CourseRow({required this.course, required this.depth});

  final CreditCourse course;
  final int depth;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final left = 16.0 + (depth * 12);
    final meta = [
      course.nature,
      course.term,
    ].where((text) => text.isNotEmpty).join(' · ');
    final courseColor = course.isPassed
        ? palette.success
        : course.isFailed
        ? palette.danger
        : palette.titleText;
    return Padding(
      padding: EdgeInsets.fromLTRB(left, 10, 16, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  course.name.isEmpty ? '未命名课程' : course.name,
                  style: TextStyle(fontSize: 13, color: courseColor),
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    style: TextStyle(fontSize: 11, color: palette.hint),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                course.creditText,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: course.passed == null
                      ? palette.labelText
                      : courseColor,
                ),
              ),
              if (course.passed != null) ...[
                const SizedBox(height: 2),
                Text(
                  course.isPassed ? '已通过' : '未通过',
                  style: TextStyle(
                    fontSize: 11,
                    color: course.isPassed ? palette.success : palette.danger,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.action,
    this.isError = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final String? action;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: palette.accent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: palette.accent, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: palette.titleText,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: isError
                          ? Theme.of(context).colorScheme.error
                          : palette.hint,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
            if (action != null)
              TextButton(
                onPressed: onTap,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(action!),
              )
            else if (onTap != null)
              Icon(Icons.chevron_right, color: palette.chevron),
          ],
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Text(text, style: TextStyle(fontSize: 13, color: palette.hint)),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
