import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import 'academic_plan_controller.dart';
import 'academic_plan_page.dart';

/// 培养计划模块：学习页学业卡片内的快捷入口，不占首页宫格。
const academicPlanManifest = AppManifest(
  id: 'academic-plan',
  label: '培养计划',
  color: Color(0xFF00A870),
  icon: Icons.menu_book_outlined,
  entry: _entry,
  showInHomeGrid: false,
  onPortalBindingChanged: _portalBindingChanged,
);

Widget _entry(BuildContext context) => const AcademicPlanPage();

Future<void> _portalBindingChanged(bool bound) =>
    AcademicPlanController.instance.onPortalBindingChanged(bound);
