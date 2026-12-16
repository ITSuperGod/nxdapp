import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import '../../core/ui/tool_icons.dart';
import 'canteen_page.dart';
import 'canteen_widgets.dart';

/// 「吃什么」食堂小程序：原生随机翻牌选食堂，支持匿名分享、评分评论、
/// 分层地点筛选与搜索。
///
/// 数据来自第三方公开服务，不需要门户登录或校园 VPN。
const whatToEatManifest = AppManifest(
  id: 'what-to-eat',
  label: '吃什么',
  color: kCanteenBrand,
  iconWidget: _tileIcon,
  entry: _entry,
);

Widget _entry(BuildContext context) => const CanteenPage();

Widget _tileIcon(BuildContext context) =>
    const ToolGlyphIcon(AppToolGlyph.canteen);
