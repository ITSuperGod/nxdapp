import 'package:flutter/material.dart';

import '../../../core/colors.dart';

/// 「我的」页那套圆角卡片，统一门户相关的几个页面共用；底色随主题明暗切换。
class PortalCard extends StatelessWidget {
  const PortalCard({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    // 用 Material 画底色：里面行的 InkWell 水波纹画在它上面才看得见，
    // 并随圆角裁剪。
    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

/// 卡片里的一行操作：图标 + 标题 + 小字说明 + 右箭头。
class PortalActionRow extends StatelessWidget {
  const PortalActionRow({
    super.key,
    required this.icon,
    required this.label,
    required this.hint,
    required this.onTap,
    required this.showDivider,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final String hint;
  final VoidCallback? onTap;
  final bool showDivider;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final color = destructive
        ? Theme.of(context).colorScheme.error
        : palette.labelText;
    return InkWell(
      onTap: onTap,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              height: 56,
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: 24,
                    child: Center(child: Icon(icon, size: 20, color: color)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: destructive ? color : palette.titleText,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          hint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: palette.hint),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: palette.chevron),
                ],
              ),
            ),
          ),
          if (showDivider)
            Padding(
              padding: const EdgeInsets.only(left: 16),
              child: Divider(height: 1, color: palette.rowDivider),
            ),
        ],
      ),
    );
  }
}
