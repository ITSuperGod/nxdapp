import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import '../../core/ui/tool_icons.dart';
import 'campus_card_controller.dart';
import 'campus_card_page.dart';

/// 一卡通（校园卡）小程序：查看余额、电子账户、本月收支与消费流水。
const campusCardManifest = AppManifest(
  id: 'campus-card',
  label: '一卡通',
  color: Color(0xFF2F9E8F),
  iconWidget: _tileIcon,
  entry: _entry,
  onPortalBindingChanged: _portalBindingChanged,
);

Widget _entry(BuildContext context) => const CampusCardPage();

Future<void> _portalBindingChanged(bool bound) =>
    CampusCardController.instance.onPortalBindingChanged(bound);

Widget _tileIcon(BuildContext context) =>
    const ToolGlyphIcon(AppToolGlyph.campusCard);
