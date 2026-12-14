import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import '../../core/ui/tool_icons.dart';
import 'library_page.dart';

/// 图书馆小程序的首页入口。
const libraryManifest = AppManifest(
  id: 'library',
  label: '图书馆',
  color: Color(0xFF26776D),
  iconWidget: _tileIcon,
  entry: _entry,
);

Widget _entry(BuildContext context) => const LibraryPage();

Widget _tileIcon(BuildContext context) =>
    const ToolGlyphIcon(AppToolGlyph.library);
