import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import '../../core/config/campus_config.dart';

/// 校园地图：打开学校提供的二维平面地图与实时小公交位置。
final campusMapManifest = AppManifest(
  id: 'campus-map',
  label: '校园地图',
  color: Color(0xFF1687E8),
  glyph: '图',
  url: kCampusMap2dUrl,
);
