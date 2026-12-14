import 'package:flutter/material.dart';

import '../../core/colors.dart';
import 'venue_booking_models.dart';

/// 场馆预约小程序的主色（偏运动的青绿，白字对比度满足可读性）。
const kVenueColor = Color(0xFF0B7F72);

/// 取当前色板下可读的主色：深色下适当提亮，避免文字发闷。
Color venueAccentOf(AppPalette palette) =>
    palette.isDark ? Color.lerp(kVenueColor, Colors.white, 0.28)! : kVenueColor;

/// 主色浅底（默认 12% 不透明度），用于图标底板、按钮底色等。
Color venueTintOf(AppPalette palette, {double alpha = 0.12}) =>
    venueAccentOf(palette).withValues(alpha: alpha);

/// 我的预约记录的状态色：优先使用业务状态 `bookStatus`，缺省退回 `status`。
Color venueRecordStatusColor(AppPalette palette, VenueMineRecord record) {
  final status = record.bookStatus ?? record.status;
  return switch (status) {
    6 => palette.success,
    2 || 3 => palette.warning,
    -1 => palette.danger,
    10 => palette.accent,
    _ => palette.hint,
  };
}

/// 圆角卡片，底色取当前色板的 surface；内部点击的水波纹不会被底色盖住。
class VenueCard extends StatelessWidget {
  const VenueCard({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.borderRadius,
  });

  final Widget child;

  /// 卡片内边距；需要点击水波纹铺满整卡时用默认的 [EdgeInsets.zero]。
  final EdgeInsetsGeometry padding;

  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppPalette.of(context).surface,
      borderRadius: borderRadius ?? BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );
  }
}

/// 区块标题，如「主校区场馆」「选择日期」。
class VenueSectionTitle extends StatelessWidget {
  const VenueSectionTitle(this.title, {super.key, this.trailing});

  final String title;

  /// 标题右侧的辅助说明或操作。
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: palette.titleText,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// 小圆角状态标签（状态文案 + 语义色）。
class VenueStatusPill extends StatelessWidget {
  const VenueStatusPill({
    super.key,
    required this.label,
    required this.color,
    this.filled = false,
  });

  final String label;
  final Color color;

  /// 为 true 时用实心色底白字，用于当前选中项。
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          height: 1.2,
          fontWeight: FontWeight.w600,
          color: filled ? Colors.white : color,
        ),
      ),
    );
  }
}

/// 我的预约摘要：标题、状态标签与场地/日期/时段/创建时间信息行。
///
/// 「我的预约」列表卡片与预约详情页头部共用这一份布局。
class VenueMineRecordSummary extends StatelessWidget {
  const VenueMineRecordSummary({
    super.key,
    required this.record,
    this.titleFontSize = 15,
    this.labelWidth = 60,
    this.rowSpacing = 6,
  });

  final VenueMineRecord record;

  /// 场馆名称字号，详情页略大。
  final double titleFontSize;

  /// 左侧信息标签列宽。
  final double labelWidth;

  /// 标题与各行、行与行之间的垂直间距。
  final double rowSpacing;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final rows = <(String, String)>[
      if (record.resourceNames.isNotEmpty) ('预约场地', record.resourceNames),
      if (record.bookDates.isNotEmpty) ('预约日期', record.bookDates),
      if (record.bookDateSlots.isNotEmpty) ('预约时段', record.bookDateSlots),
      if (record.createTime.isNotEmpty) ('创建时间', record.createTime),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                record.eventName.isNotEmpty ? record.eventName : '场馆预约',
                style: TextStyle(
                  fontSize: titleFontSize,
                  fontWeight: FontWeight.w600,
                  color: palette.titleText,
                ),
              ),
            ),
            if (record.statusDesc.isNotEmpty) ...[
              const SizedBox(width: 8),
              VenueStatusPill(
                label: record.statusDesc,
                color: venueRecordStatusColor(palette, record),
              ),
            ],
          ],
        ),
        for (final (label, value) in rows) ...[
          SizedBox(height: rowSpacing),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: labelWidth,
                child: Text(
                  label,
                  style: TextStyle(fontSize: 12, color: palette.hint),
                ),
              ),
              Expanded(
                child: Text(
                  value,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: palette.labelText,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// 底部固定操作栏：可选说明文字 + 占满宽度的主操作按钮。
///
/// 预约提交与取消预约共用同一套安全区、顶部分隔线和按钮高度。
class VenueBottomActionBar extends StatelessWidget {
  const VenueBottomActionBar({
    super.key,
    required this.label,
    required this.onPressed,
    this.color,
    this.summary,
  });

  /// 按钮文案。
  final String label;

  /// 点击回调；为空时按钮禁用。
  final VoidCallback? onPressed;

  /// 按钮底色；为空时沿用主题主色。
  final Color? color;

  /// 按钮上方的说明文案；为空时不显示。
  final String? summary;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Material(
      color: palette.surface,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: palette.divider)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (summary case final text?) ...[
                Text(
                  text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: palette.labelText,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              SizedBox(
                height: 46,
                child: FilledButton(
                  onPressed: onPressed,
                  style: FilledButton.styleFrom(
                    backgroundColor: color,
                    foregroundColor: Colors.white,
                  ),
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 场馆预约通用状态视图：加载中、空态或错误，可附带重试按钮。
class VenueStateView extends StatelessWidget {
  const VenueStateView({
    super.key,
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.loading = false,
    this.isError = false,
    this.secondary,
  });

  final IconData icon;

  /// 主体提示文案。
  final String message;

  /// 操作按钮文案；为空时不显示按钮。
  final String? actionLabel;

  final VoidCallback? onAction;

  /// 为 true 时显示转圈而不是图标。
  final bool loading;

  /// 是否为错误态（用错误色显示提示）。
  final bool isError;

  /// 次要说明文字。
  final String? secondary;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = venueAccentOf(palette);
    final errorColor = palette.danger;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 32, 32, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (loading)
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              )
            else
              Icon(
                icon,
                size: 40,
                color: isError
                    ? errorColor.withValues(alpha: 0.75)
                    : palette.hint.withValues(alpha: 0.6),
              ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.5,
                color: isError ? errorColor : palette.labelText,
              ),
            ),
            if (secondary case final text?) ...[
              const SizedBox(height: 4),
              Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: palette.hint,
                ),
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 14),
              FilledButton.tonal(
                onPressed: onAction,
                style: FilledButton.styleFrom(
                  backgroundColor: venueTintOf(palette),
                  foregroundColor: accent,
                ),
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 未绑定统一门户时的整页引导卡。
class VenuePortalGuide extends StatelessWidget {
  const VenuePortalGuide({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = venueAccentOf(palette);
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        24 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        VenueCard(
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: venueTintOf(palette),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.link_rounded, color: accent, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '先绑定统一门户',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: palette.titleText,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '场馆预约需要学校统一身份认证。绑定后即可查看场馆、选择时段并预约。',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: palette.labelText,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '去绑定 ›',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
