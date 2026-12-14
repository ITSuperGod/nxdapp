import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import '../../core/colors.dart';

/// 工具宫格里的一个小程序入口。
///
/// 视觉：大圆角浅色底块 + 品牌色图形图标 + 名称；深浅主题自动换底色和图标亮度。
class AppGridItem extends StatelessWidget {
  const AppGridItem({super.key, required this.app, required this.onTap});

  final AppManifest app;

  final VoidCallback onTap;

  /// 图标底块边长。
  static const tileSize = 56.0;

  /// 图标图形边长。
  static const iconSize = 26.0;

  /// 名称区域最多占用的行数。
  static const labelLines = 2;

  /// 名称区域高度（含行高），由宫格统一按同一公式排版。
  static double labelHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(12) * 1.25 * labelLines;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final brand = app.color ?? palette.accent;
    final dark = palette.isDark;
    // 深色下把品牌色提亮，避免在深色底上发闷；底块用品牌色低透明度叠在卡片
    // 底色上，得到同色系的浅底。
    final iconColor = dark ? Color.lerp(brand, palette.titleText, 0.3)! : brand;
    final tileColor = Color.alphaBlend(
      brand.withValues(alpha: dark ? 0.24 : 0.12),
      palette.surface,
    );
    return Semantics(
      button: true,
      label: app.label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: tileSize,
              height: tileSize,
              decoration: BoxDecoration(
                color: tileColor,
                borderRadius: BorderRadius.circular(18),
              ),
              alignment: Alignment.center,
              child: IconTheme(
                data: IconThemeData(color: iconColor, size: iconSize),
                child: SizedBox.square(
                  dimension: iconSize,
                  child: Builder(builder: _buildIcon),
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: labelHeight(context),
              child: Text(
                app.label,
                maxLines: labelLines,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: palette.labelText,
                  fontSize: 12,
                  height: 1.25,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 底块里的图形：自定义图形 > 单字 glyph > Material 图标。
  Widget _buildIcon(BuildContext context) {
    if (app.iconWidget case final build?) {
      // 图形自己决定怎么响应尺寸与颜色（颜色从 IconTheme 取）。
      return build(context);
    }
    final iconColor =
        IconTheme.of(context).color ?? AppPalette.of(context).titleText;
    if (app.glyph case final glyph?) {
      return Center(
        child: Text(
          glyph,
          style: TextStyle(
            color: iconColor,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }
    return Icon(app.icon, color: iconColor, size: iconSize);
  }
}
