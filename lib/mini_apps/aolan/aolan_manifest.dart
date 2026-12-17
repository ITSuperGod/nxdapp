import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import '../../core/ui/tool_icons.dart';
import 'aolan_page.dart';

/// 奥蓝学生管理系统：独立账号密码 + 图形验证码登录的原生只读小程序。
///
/// 不使用统一门户会话，也不通过 WebView；会话 Cookie 单独保存在安全存储中。
const aolanManifest = AppManifest(
  id: 'aolan',
  label: '奥蓝',
  color: Color(0xFF1E6FD9),
  iconWidget: _tileIcon,
  entry: _entry,
);

Widget _entry(BuildContext context) => const AolanPage();

Widget _tileIcon(BuildContext context) =>
    const ToolGlyphIcon(AppToolGlyph.aolan);
