import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import '../../core/ui/tool_icons.dart';

/// 学习通作业：用通用 H5 承载页直接打开超星的学生作业列表。
///
/// 页面需要超星账号，与统一门户无关，所以不开 `requiresPortal`；
/// 用户首次在网页里登录后，登录态由 WebView 自行保存。
const chaoxingWorkManifest = AppManifest(
  id: 'chaoxing-work',
  label: '学习通作业',
  color: Color(0xFF2F54EB),
  iconWidget: _tileIcon,
  url: 'https://mooc1-api.chaoxing.com/work/stu-work',
  showAppBar: false,
  backNavigatesWebHistory: false,
);

Widget _tileIcon(BuildContext context) =>
    const ToolGlyphIcon(AppToolGlyph.chaoxingWork);
