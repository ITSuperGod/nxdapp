import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import '../../core/ui/tool_icons.dart';
import 'venue_booking_page.dart';
import 'venue_booking_widgets.dart';

/// 场馆预约小程序：原生查看校内 6 个体育场馆的可约日期、场地与时段，
/// 支持在线预约、查看我的预约与取消。
const venueBookingManifest = AppManifest(
  id: 'venue-booking',
  label: '场馆预约',
  color: kVenueColor,
  iconWidget: _tileIcon,
  entry: _entry,
);

Widget _entry(BuildContext context) => const VenueBookingPage();

Widget _tileIcon(BuildContext context) =>
    const ToolGlyphIcon(AppToolGlyph.venue);
