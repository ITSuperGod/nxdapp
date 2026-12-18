import 'package:flutter/material.dart';

import '../../core/academic/course_credits.dart';
import '../../core/colors.dart';
import '../../core/credit_format.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/time_format.dart';
import 'academic_plan_controller.dart';
import 'academic_plan_models.dart';

/// 培养计划详情页：展示登录后教务绑定到本人的官方方案与各学期课程。
class AcademicPlanPage extends StatefulWidget {
  const AcademicPlanPage({super.key, this.controller});

  /// 可注入独立状态；默认使用全局实例。
  final AcademicPlanController? controller;

  @override
  State<AcademicPlanPage> createState() => _AcademicPlanPageState();
}

class _AcademicPlanPageState extends State<AcademicPlanPage> {
  late final _controller = widget.controller ?? AcademicPlanController.instance;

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
      appBar: AppBar(title: const Text('培养计划')),
      body: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          final c = _controller;
          final plan = c.plan;
          return ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              _StatusHeader(controller: c),
              if (plan != null) ...[
                const SizedBox(height: 12),
                if (plan.terms.isEmpty)
                  const _Card(child: _Hint('培养方案暂未返回学期课程'))
                else
                  for (var i = 0; i < plan.terms.length; i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    _Card(
                      child: _TermBlock(
                        plan: plan,
                        term: plan.terms[i],
                        initiallyExpanded: false,
                        earnedCourses: c.earnedCourses,
                      ),
                    ),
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

  final AcademicPlanController controller;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final c = controller;
    final plan = c.plan;
    final errorColor = Theme.of(context).colorScheme.error;

    if (!c.portalBound) {
      return _Card(
        child: _Placeholder(
          icon: Icons.link_off,
          title: '未绑定统一门户',
          subtitle: '培养计划需要门户身份，请先到「我的 → 绑定统一门户」完成绑定。',
          onTap: () => AppNavigation.push(context, '/portal-bind'),
        ),
      );
    }
    if (plan == null) {
      return _Card(
        child: _Placeholder(
          icon: Icons.menu_book_outlined,
          title: c.loading ? '正在获取培养计划…' : '暂无培养计划',
          subtitle: c.error ?? '数据来自教务个人培养方案。',
          isError: !c.loading && c.error != null,
          onTap: c.loading ? null : c.refresh,
          action: c.loading ? null : '重试',
        ),
      );
    }

    final meta = [
      plan.major,
      plan.grade,
      plan.educationType,
    ].where((text) => text.isNotEmpty).join(' · ');
    final extra = [
      if (plan.department.isNotEmpty) plan.department,
      if (plan.durationYears != null)
        '学制 ${plan.durationYears == plan.durationYears!.roundToDouble() ? plan.durationYears!.toStringAsFixed(0) : plan.durationYears} 年',
    ].join(' · ');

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
                    Icons.menu_book_outlined,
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
                        plan.name,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: palette.titleText,
                          height: 1.35,
                        ),
                      ),
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          meta,
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.labelText,
                            height: 1.4,
                          ),
                        ),
                      ],
                      const SizedBox(height: 3),
                      Text(
                        c.error ?? '更新于 ${formatFullTime(plan.fetchedAt)}',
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
                          tooltip: '刷新培养计划',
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
                    spacing: 18,
                    runSpacing: 8,
                    children: [
                      _SummaryStat(label: '最低修读', value: plan.minCreditsText),
                      _SummaryStat(
                        label: '已修学分',
                        value: plan.completedCreditsText,
                      ),
                      _SummaryStat(
                        label: '计划课程',
                        value:
                            '${plan.courseCount} 门 · ${plan.terms.length} 个学期',
                      ),
                    ],
                  ),
                  if (extra.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      extra,
                      style: TextStyle(fontSize: 11, color: palette.hint),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    '方案与课程来自教务个人培养计划，课程状态依据成绩查询中的及格记录，以教务系统最终审核为准',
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

class _SummaryStat extends StatelessWidget {
  const _SummaryStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: palette.titleText,
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontSize: 11, color: palette.hint)),
      ],
    );
  }
}

/// 一个学期的课程列表，默认折叠。
class _TermBlock extends StatefulWidget {
  const _TermBlock({
    required this.plan,
    required this.term,
    required this.initiallyExpanded,
    required this.earnedCourses,
  });

  final AcademicPlan plan;
  final AcademicPlanTerm term;
  final bool initiallyExpanded;
  final List<EarnedCourse>? earnedCourses;

  @override
  State<_TermBlock> createState() => _TermBlockState();
}

class _TermBlockState extends State<_TermBlock> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final term = widget.term;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        term.display.isEmpty ? term.code : term.display,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: palette.titleText,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${term.count} 门课程 · ${term.creditsText} 学分',
                        style: TextStyle(fontSize: 12, color: palette.hint),
                      ),
                    ],
                  ),
                ),
                Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  size: 20,
                  color: palette.chevron,
                ),
              ],
            ),
          ),
        ),
        if (_expanded)
          for (final course in term.courses) ...[
            Divider(height: 1, indent: 16, color: palette.rowDivider),
            _CourseRow(
              plan: widget.plan,
              course: course,
              earnedCourses: widget.earnedCourses,
            ),
          ],
      ],
    );
  }
}

class _CourseRow extends StatelessWidget {
  const _CourseRow({
    required this.plan,
    required this.course,
    required this.earnedCourses,
  });

  final AcademicPlan plan;
  final AcademicPlanCourse course;
  final List<EarnedCourse>? earnedCourses;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final status = course.creditStatus(earnedCourses);
    final courseColor = status == AcademicPlanCourseCreditStatus.earned
        ? palette.success
        : status == AcademicPlanCourseCreditStatus.notEarned
        ? palette.hint
        : palette.titleText;
    final creditColor = status == AcademicPlanCourseCreditStatus.unknown
        ? palette.labelText
        : courseColor;
    final groupProgress = plan.groupProgressForCourse(course, earnedCourses);
    final groupText = _groupProgressText(groupProgress);
    final groupColor = groupProgress == null
        ? palette.hint
        : groupProgress.unknown
        ? palette.hint
        : groupProgress.completed
        ? palette.success
        : palette.hint;
    final meta = [
      course.nature.isEmpty ? course.category : course.nature,
      if (course.groupName.isNotEmpty) course.groupName,
      course.college,
    ].where((text) => text.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        course.name.isEmpty ? '未命名课程' : course.name,
                        style: TextStyle(fontSize: 13, color: courseColor),
                      ),
                    ),
                    if (course.isMajor) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: palette.accent.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '主干',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: palette.accent,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    style: TextStyle(fontSize: 11, color: palette.hint),
                  ),
                ],
                if (groupText != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    groupText,
                    style: TextStyle(fontSize: 11, color: groupColor),
                  ),
                ],
                if (course.note.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    '备注：${course.note}',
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
                  color: creditColor,
                ),
              ),
              if (status != AcademicPlanCourseCreditStatus.unknown) ...[
                const SizedBox(height: 2),
                Text(
                  status == AcademicPlanCourseCreditStatus.earned
                      ? '已获学分'
                      : '未获学分',
                  style: TextStyle(fontSize: 11, color: courseColor),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

String? _groupProgressText(AcademicPlanGroupProgress? progress) {
  if (progress == null) return null;
  final required = formatCreditValue(progress.group.requiredCredits ?? 0);
  if (progress.unknown) {
    return '课组要求 $required 学分 · 成绩数据不可用';
  }
  if (progress.completed) {
    return '课组要求已满足（${formatCreditValue(progress.earnedCredits)} / $required 学分）';
  }
  return '课组进度 ${formatCreditValue(progress.earnedCredits)} / $required 学分';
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
