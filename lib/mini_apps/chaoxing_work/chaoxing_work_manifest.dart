import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import '../../core/ui/tool_icons.dart';
import 'chaoxing_work_page.dart';

/// 学习通作业：原生页面承载学习通登录与未完成作业读取。
///
/// 页面需要超星账号，与统一门户无关，所以不开 `requiresPortal`；
/// 登录态由页面内 WebView 会话自行保存。
const chaoxingWorkManifest = AppManifest(
  id: 'chaoxing-work',
  label: '学习通作业',
  color: Color(0xFF2F54EB),
  iconWidget: _tileIcon,
  entry: _entry,
);

Widget _entry(BuildContext context) => const ChaoxingWorkPage();

Widget _tileIcon(BuildContext context) =>
    const ToolGlyphIcon(AppToolGlyph.chaoxingWork);
