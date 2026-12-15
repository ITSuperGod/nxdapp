import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import 'credit_categories_controller.dart';
import 'credit_categories_page.dart';

/// 学分分类模块：学习页学业卡片内的快捷入口，不占首页宫格。
const creditCategoriesManifest = AppManifest(
  id: 'credit-categories',
  label: '学分分类',
  color: Color(0xFF0082EF),
  icon: Icons.donut_large_outlined,
  entry: _entry,
  showInHomeGrid: false,
  onPortalBindingChanged: _portalBindingChanged,
);

Widget _entry(BuildContext context) => const CreditCategoriesPage();

Future<void> _portalBindingChanged(bool bound) =>
    CreditCategoriesController.instance.onPortalBindingChanged(bound);
