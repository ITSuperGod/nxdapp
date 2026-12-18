import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/colors.dart';
import '../../core/navigation/app_page.dart';
import 'aolan_controller.dart';
import 'aolan_evaluation_page.dart';
import 'aolan_models.dart';
import 'aolan_widgets.dart';

/// 单个申请表单的只读详情页；需要打分的测评类可进入专用评分页。
class AolanFormDetailPage extends StatefulWidget {
  const AolanFormDetailPage({
    super.key,
    required this.controller,
    required this.form,
  });

  final AolanController controller;
  final AolanFormDefinition form;

  @override
  State<AolanFormDetailPage> createState() => _AolanFormDetailPageState();
}

class _AolanFormDetailPageState extends State<AolanFormDetailPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(widget.controller.ensureFormLoaded(widget.form));
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final controller = widget.controller;
    final form = widget.form;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final page = controller.formPage(form.km);
        final loading = controller.isFormLoading(form.km);
        final error = controller.formError(form.km);
        return Scaffold(
          backgroundColor: palette.pageBg,
          appBar: AppBar(
            title: Text(form.label),
            actions: [
              IconButton(
                tooltip: '刷新',
                onPressed: loading
                    ? null
                    : () => unawaited(
                        controller.ensureFormLoaded(form, force: true),
                      ),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: _buildBody(context, controller, form, page, loading, error),
        );
      },
    );
  }

  Future<void> _openEvaluation() async {
    final kind = widget.form.evaluation;
    if (kind == null) return;
    await Navigator.of(context).push<void>(
      AppPageRoute<void>(
        builder: (_) =>
            AolanEvaluationPage(controller: widget.controller, kind: kind),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AolanController controller,
    AolanFormDefinition form,
    AolanFormPage? page,
    bool loading,
    String? error,
  ) {
    final palette = AppPalette.of(context);
    if (page == null) {
      if (loading) {
        return const AolanLoadingView(label: '正在加载只读内容…');
      }
      if (error != null) {
        return AolanStateView(
          icon: Icons.cloud_off_rounded,
          title: '内容加载失败',
          message: error,
          actionLabel: '重试',
          onAction: () =>
              unawaited(controller.ensureFormLoaded(form, force: true)),
        );
      }
      return AolanStateView(
        icon: Icons.lock_outline_rounded,
        title: '需要重新登录',
        message: controller.sessionNotice ?? '登录状态可能已失效，请返回重新登录奥蓝。',
        actionLabel: '返回',
        onAction: () => Navigator.of(context).maybePop(),
      );
    }
    if (!page.available) {
      final unavailable = AolanStateView(
        icon: Icons.lock_outline_rounded,
        title: '${page.title}暂未开放',
        message: page.notice ?? '学校暂未开放该功能，当前无法查看。',
      );
      if (!form.supportsScoring) return unavailable;
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
            child: _ScoringEntryCard(
              form: form,
              onTap: () => unawaited(_openEvaluation()),
            ),
          ),
          Expanded(child: unavailable),
        ],
      );
    }
    final children = <Widget>[
      if (loading) ...[
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            minHeight: 3,
            color: palette.accent,
            backgroundColor: palette.divider,
          ),
        ),
        const SizedBox(height: 10),
      ],
      if (error != null) ...[
        AolanInlineError(
          message: error,
          onRetry: () =>
              unawaited(controller.ensureFormLoaded(form, force: true)),
        ),
        const SizedBox(height: 10),
      ],
      if (form.supportsScoring) ...[
        _ScoringEntryCard(
          form: form,
          onTap: () => unawaited(_openEvaluation()),
        ),
        const SizedBox(height: 12),
      ],
      if (page.notice != null && page.notice!.isNotEmpty) ...[
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: palette.accent.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, size: 18, color: palette.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  page.notice!,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.5,
                    color: palette.titleText,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      if (page.fields.isNotEmpty) ...[
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.divider),
          ),
          child: Column(
            children: [
              for (var i = 0; i < page.fields.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 14,
                    endIndent: 14,
                    color: palette.rowDivider,
                  ),
                _FieldTile(field: page.fields[i]),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      for (final table in page.tables) ...[
        _TableView(table: table),
        const SizedBox(height: 12),
      ],
      if (page.fields.isEmpty && page.tables.isEmpty && page.notice == null)
        const AolanStateView(
          icon: Icons.inbox_outlined,
          title: '暂无可展示内容',
          message: '可能尚未填写或提交，或学校暂未开放填写。',
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
        child: Text(
          form.supportsScoring
              ? '下方内容仅支持只读查看；打分与重新打分请进入奥蓝专用评分页完成。'
              : '以上内容仅支持只读查看，本版本不提供修改或提交。',
          style: TextStyle(fontSize: 12, height: 1.5, color: palette.hint),
        ),
      ),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: children,
    );
  }
}

class _ScoringEntryCard extends StatelessWidget {
  const _ScoringEntryCard({required this.form, required this.onTap});

  final AolanFormDefinition form;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final kind = form.evaluation;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: palette.accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.accent.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.edit_note_rounded, size: 22, color: palette.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  kind == null ? '支持打分' : '${kind.label}打分',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: palette.titleText,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '进入奥蓝专用评分页填写并提交，支持打分或重新打分；其余事务仍仅支持只读查看。',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: palette.labelText,
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: onTap,
                  icon: const Icon(Icons.rate_review_outlined, size: 18),
                  label: const Text('开始打分'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FieldTile extends StatelessWidget {
  const _FieldTile({required this.field});

  final AolanFormField field;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final declared = field.declaredValue.trim();
    final original = field.originalValue.trim();
    final rows = <(String, String)>[];
    if (declared.isNotEmpty && original.isNotEmpty && declared != original) {
      rows
        ..add(('申报值', declared))
        ..add(('原值', original));
    } else if (declared.isNotEmpty) {
      rows.add(('当前值', declared));
    } else if (original.isNotEmpty) {
      rows.add(('原值', original));
    } else {
      rows.add(('当前值', '—'));
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            field.label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: palette.titleText,
            ),
          ),
          const SizedBox(height: 6),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 52,
                    child: Text(
                      row.$1,
                      style: TextStyle(fontSize: 13, color: palette.hint),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      row.$2,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.45,
                        color: palette.labelText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _TableView extends StatelessWidget {
  const _TableView({required this.table});

  final AolanFormTable table;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final headers = table.headers;
    final rows = table.rows;
    if (headers.isEmpty) {
      return Container(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: palette.divider),
        ),
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Divider(height: 1, color: palette.rowDivider),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    for (final cell in rows[i])
                      if (cell.isNotEmpty)
                        Text(
                          cell,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.45,
                            color: palette.titleText,
                          ),
                        ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    }
    final columnCount = [
      headers.length,
      for (final row in rows) row.length,
    ].reduce((a, b) => a > b ? a : b);
    String cellAt(List<String> row, int index) =>
        index < row.length ? row[index] : '';
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.divider),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          horizontalMargin: 14,
          columnSpacing: 20,
          headingRowHeight: 42,
          dataRowMinHeight: 38,
          dataRowMaxHeight: 64,
          dividerThickness: 0.6,
          columns: [
            for (var i = 0; i < columnCount; i++)
              DataColumn(
                label: Text(
                  cellAt(headers, i),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: palette.titleText,
                  ),
                ),
              ),
          ],
          rows: [
            for (final row in rows)
              DataRow(
                cells: [
                  for (var i = 0; i < columnCount; i++)
                    DataCell(
                      Text(
                        cellAt(row, i),
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: palette.labelText,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
