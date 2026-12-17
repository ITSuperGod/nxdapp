import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/colors.dart';
import '../../core/navigation/app_page.dart';
import 'aolan_controller.dart';
import 'aolan_form_detail_page.dart';
import 'aolan_models.dart';

/// 申请表单目录：只读查看各申请的状态与审批进度。
class AolanFormsView extends StatelessWidget {
  const AolanFormsView({super.key, required this.controller});

  final AolanController controller;

  Future<void> _openForm(BuildContext context, AolanFormDefinition form) async {
    await Navigator.of(context).push<void>(
      AppPageRoute<void>(
        builder: (_) => AolanFormDetailPage(controller: controller, form: form),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: palette.accent.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.visibility_outlined, size: 18, color: palette.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '首期仅支持查看各申请的已填内容与审批状态，本版本不提供填写、修改或提交。',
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
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.divider),
          ),
          child: Column(
            children: [
              for (var i = 0; i < aolanForms.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: 14,
                    endIndent: 14,
                    color: palette.rowDivider,
                  ),
                _FormTile(
                  form: aolanForms[i],
                  onTap: () => unawaited(_openForm(context, aolanForms[i])),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _FormTile extends StatelessWidget {
  const _FormTile({required this.form, required this.onTap});

  final AolanFormDefinition form;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    form.label,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: palette.titleText,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    form.description,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: palette.labelText,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, color: palette.chevron),
          ],
        ),
      ),
    );
  }
}
