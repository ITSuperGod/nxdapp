import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import '../../core/config/campus_config.dart';

/// 学科竞赛系统：浏览竞赛通知，并进入学校竞赛业务系统。
final competitionManifest = AppManifest(
  id: 'competition',
  label: '竞赛系统',
  color: Color(0xFF6554C0),
  icon: Icons.emoji_events_outlined,
  url: kCompetitionSystemUrl,
);
