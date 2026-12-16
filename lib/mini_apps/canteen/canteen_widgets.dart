import 'package:flutter/material.dart';

import '../../core/colors.dart';
import 'canteen_api.dart';

/// 食堂小程序的工具入口色，直接沿用 App 主色，和全局页面保持一致。
const Color kCanteenBrand = Color(0xFF0082EF);

/// 取当前主题下适合文字与图标的强调色；食堂不再单独使用橙色主题。
Color canteenAccentOf(AppPalette palette) => palette.accent;

/// 强调色浅底，默认 12% 不透明度。
Color canteenTintOf(AppPalette palette, {double alpha = 0.12}) =>
    palette.accent.withValues(alpha: alpha);

/// 强调色实心按钮与悬浮按钮上的前景色，深色模式下跟随主题保证对比度。
Color canteenOnAccentOf(BuildContext context) =>
    Theme.of(context).colorScheme.onPrimary;

/// 统一的圆角卡片容器。
class CanteenCard extends StatelessWidget {
  /// 创建卡片。
  const CanteenCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
  });

  /// 卡片内容。
  final Widget child;

  /// 内边距。
  final EdgeInsetsGeometry padding;

  /// 外边距。
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.divider.withValues(alpha: 0.65)),
      ),
      child: child,
    );
  }
}

/// 食堂照片网络图片，带加载占位与失败兜底。
class CanteenImage extends StatelessWidget {
  /// 创建图片；[path] 可以是服务端返回的相对路径。
  const CanteenImage({
    super.key,
    required this.path,
    this.fit = BoxFit.cover,
    this.fallbackIconSize = 28,
    this.semanticLabel,
  });

  /// 图片路径或完整地址。
  final String path;

  /// 填充方式。
  final BoxFit fit;

  /// 兜底图标的尺寸。
  final double fallbackIconSize;

  /// 无障碍描述。
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final url = canteenAssetUrl(path);
    if (url.isEmpty) {
      return CanteenImageFallback(iconSize: fallbackIconSize);
    }
    return Image.network(
      url,
      fit: fit,
      semanticLabel: semanticLabel,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return ColoredBox(
          color: AppPalette.of(context).pageBg,
          child: Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppPalette.of(context).hint,
              ),
            ),
          ),
        );
      },
      errorBuilder: (context, error, stackTrace) =>
          CanteenImageFallback(iconSize: fallbackIconSize),
    );
  }
}

/// 照片缺失或加载失败时的占位图。
class CanteenImageFallback extends StatelessWidget {
  /// 创建占位图。
  const CanteenImageFallback({super.key, this.iconSize = 28});

  /// 图标尺寸。
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ColoredBox(
      color: palette.pageBg,
      child: Center(
        child: Icon(
          Icons.ramen_dining_rounded,
          size: iconSize,
          color: palette.hint.withValues(alpha: 0.7),
        ),
      ),
    );
  }
}

/// 只读星级展示，按四舍五入显示整星。
class CanteenStars extends StatelessWidget {
  /// 创建星级展示。
  const CanteenStars({
    super.key,
    required this.average,
    this.size = 14,
    this.color,
  });

  /// 平均分。
  final double average;

  /// 单颗星尺寸。
  final double size;

  /// 点亮颜色，默认使用提醒橙。
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final active = color ?? palette.warning;
    final filled = average.round().clamp(0, 5);
    return Semantics(
      label: '评分 ${average.toStringAsFixed(1)} 星',
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var index = 1; index <= 5; index++)
              Icon(
                index <= filled
                    ? Icons.star_rounded
                    : Icons.star_outline_rounded,
                size: size,
                color: index <= filled
                    ? active
                    : palette.hint.withValues(alpha: 0.55),
              ),
          ],
        ),
      ),
    );
  }
}

/// 地点小标签，显示区域与细分地点。
class CanteenLocationPill extends StatelessWidget {
  /// 创建地点标签。
  const CanteenLocationPill(this.label, {super.key});

  /// 地点文字，例如「西苑 · 西老2层」。
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = canteenAccentOf(palette);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: canteenTintOf(palette),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.place_rounded, size: 13, color: accent),
          const SizedBox(width: 2),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: accent,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 区块标题，可附带右侧的小字说明。
class CanteenSectionTitle extends StatelessWidget {
  /// 创建区块标题。
  const CanteenSectionTitle(this.title, {super.key, this.trailing});

  /// 标题文字。
  final String title;

  /// 右侧说明。
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: palette.titleText,
            ),
          ),
        ),
        if (trailing case final text?)
          Text(text, style: TextStyle(fontSize: 12, color: palette.hint)),
      ],
    );
  }
}
