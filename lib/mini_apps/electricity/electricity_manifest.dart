import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import '../../core/ui/tool_icons.dart';
import 'electricity_controller.dart';
import 'electricity_page.dart';

/// 宿舍电费小程序：查看余额、历史用量与更换宿舍。
const electricityManifest = AppManifest(
  id: 'electricity',
  label: '宿舍电费',
  color: Color(0xFFFF7D00),
  iconWidget: _tileIcon,
  entry: _entry,
  onPortalBindingChanged: _portalBindingChanged,
);

Widget _entry(BuildContext context) => const ElectricityPage();

Future<void> _portalBindingChanged(bool bound) =>
    ElectricityController.instance.onPortalBindingChanged(bound);

Widget _tileIcon(BuildContext context) =>
    const ToolGlyphIcon(AppToolGlyph.electricity);
