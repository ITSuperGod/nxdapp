import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/colors.dart';
import 'venue_booking_controller.dart';
import 'venue_booking_models.dart';
import 'venue_booking_widgets.dart';

/// 公告卡片：展示场馆公告标题与正文。
class VenueAnnouncementCard extends StatelessWidget {
  const VenueAnnouncementCard({super.key, required this.announcement});

  final VenueAnnouncement announcement;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: palette.warning.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.campaign_outlined, size: 20, color: palette.warning),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  announcement.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: palette.titleText,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  announcement.content,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: palette.labelText,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 场馆概览卡片：名称、简介、限次与开放时间要点，以及可展开的管理规定。
class VenueOverviewCard extends StatelessWidget {
  const VenueOverviewCard({
    super.key,
    required this.detail,
    required this.controller,
  });

  final VenueEventDetail detail;
  final VenueBookingController controller;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = venueAccentOf(palette);
    final rules = controller.rules;
    final facts = <String>[
      if (rules.maxSlotsOnce case final max?) '每次最多预约 $max 个时段',
      if (rules.hasDailyOpenWindow)
        '每日开放预约 ${rules.openStartTime}–'
            '${rules.openStartType == 1 ? '次日 ' : ''}${rules.openEndTime}',
      if (venueTimeRangeLabel(controller.minAndMax) case final range
          when range.isNotEmpty)
        '场地开放时间 $range',
    ];
    final needsPlatform = detail.needApproval == 1 || detail.needForm == 1;
    return VenueCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: venueTintOf(palette),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  Icons.sports_tennis_rounded,
                  color: accent,
                  size: 21,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      detail.name.isNotEmpty ? detail.name : controller.title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                      ),
                    ),
                    if (detail.brief.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        detail.brief,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: palette.labelText,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          for (final fact in facts) ...[
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(Icons.circle, size: 5, color: accent),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    fact,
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
          if (needsPlatform) ...[
            const SizedBox(height: 8),
            Text(
              '该场馆需要审批或填写表单，请前往学校场馆预约平台办理。',
              style: TextStyle(fontSize: 12, color: palette.warning),
            ),
          ],
          if (detail.contentText.isNotEmpty) ...[
            const SizedBox(height: 4),
            Theme(
              data: Theme.of(context)
                  .copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 10),
                shape: const Border(),
                collapsedShape: const Border(),
                iconColor: accent,
                collapsedIconColor: palette.hint,
                title: Text(
                  '场馆管理规定',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: palette.labelText,
                  ),
                ),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      detail.contentText,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.6,
                        color: palette.labelText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else
            const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// 日期选择区块：横向列出可预约日期及各自的日期状态。
class VenueDateSection extends StatelessWidget {
  const VenueDateSection({super.key, required this.controller});

  final VenueBookingController controller;

  String _statusLabelFor(String date) {
    for (final status in controller.dateStatuses) {
      if (status.date == date) return status.label;
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final c = controller;
    final dates = c.visibleDates;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VenueSectionTitle(
          '选择日期',
          trailing: Text(
            '共 ${dates.length} 天',
            style: TextStyle(fontSize: 12, color: palette.hint),
          ),
        ),
        if (dates.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Text(
              '该场馆暂无可预约日期',
              style: TextStyle(fontSize: 13, color: palette.labelText),
            ),
          )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final date in dates)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: VenueDateChip(
                      date: date,
                      selected: c.selectedDate == date,
                      statusLabel: _statusLabelFor(date),
                      onTap: () => unawaited(c.selectDate(date)),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 场地选择区块：横向列出场地、切换选中项并查看场地详情。
class VenueResourceSection extends StatelessWidget {
  const VenueResourceSection({
    super.key,
    required this.controller,
    required this.onShowResourceDetail,
  });

  final VenueBookingController controller;

  /// 点击「查看场地详情」时执行，由页面负责加载并弹出详情面板。
  final VoidCallback onShowResourceDetail;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = venueAccentOf(palette);
    final c = controller;
    final Widget content;
    if (c.resourcesLoading) {
      content = Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            const SizedBox(width: 10),
            Text(
              '正在加载场地…',
              style: TextStyle(fontSize: 13, color: palette.labelText),
            ),
          ],
        ),
      );
    } else if (c.resourcesError != null) {
      content = Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                c.resourcesError!,
                style: TextStyle(fontSize: 13, color: palette.danger),
              ),
            ),
            TextButton(
              onPressed: () => unawaited(c.reloadCurrent()),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    } else if (c.resources.isEmpty) {
      content = Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          '该日期暂无可预约场地',
          style: TextStyle(fontSize: 13, color: palette.labelText),
        ),
      );
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final resource in c.resources)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: VenueResourceChip(
                      resource: resource,
                      selected: c.selectedResourceId == resource.id,
                      onTap: () => unawaited(c.selectResource(resource.id)),
                    ),
                  ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: c.selectedResourceId == null || c.detailLoading
                  ? null
                  : onShowResourceDetail,
              style: TextButton.styleFrom(
                foregroundColor: accent,
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
              icon: c.detailLoading
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.info_outline_rounded, size: 16),
              label: const Text('查看场地详情'),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const VenueSectionTitle('选择场地'),
        VenueCard(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: content,
        ),
      ],
    );
  }
}

/// 时段选择区块：展示开放时间提示、已选数量与可点选时段网格。
class VenueSlotSection extends StatelessWidget {
  const VenueSlotSection({
    super.key,
    required this.controller,
    required this.onToggleSlot,
  });

  final VenueBookingController controller;

  /// 点击可约时段时执行。
  final ValueChanged<VenueSlot> onToggleSlot;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = venueAccentOf(palette);
    final c = controller;
    final selectedCount = c.selectedSlots.length;
    final max = c.rules.maxSlotsOnce;
    final trailingText = selectedCount == 0
        ? (max != null ? '最多选 $max 个' : '')
        : (max != null ? '已选 $selectedCount/$max' : '已选 $selectedCount');
    final openNotice = c.openNotice;
    final Widget content;
    if (c.slotsLoading) {
      content = const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      );
    } else if (c.slotsError != null) {
      content = Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Column(
          children: [
            Text(
              c.slotsError!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: palette.danger),
            ),
            const SizedBox(height: 8),
            FilledButton.tonal(
              onPressed: () => unawaited(c.retrySlots()),
              style: FilledButton.styleFrom(
                backgroundColor: venueTintOf(palette),
                foregroundColor: accent,
              ),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    } else if (c.slots.isEmpty) {
      content = Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: Text(
            '当天该场地暂无可预约时段',
            style: TextStyle(fontSize: 13, color: palette.labelText),
          ),
        ),
      );
    } else {
      content = LayoutBuilder(
        builder: (context, constraints) {
          final itemWidth = (constraints.maxWidth - 8) / 2;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final slot in c.slots)
                SizedBox(
                  width: itemWidth,
                  child: VenueSlotTile(
                    slot: slot,
                    selected: c.isSlotSelected(slot),
                    onTap: c.canSelectSlots ? () => onToggleSlot(slot) : null,
                  ),
                ),
            ],
          );
        },
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VenueSectionTitle(
          '选择时段',
          trailing: trailingText.isEmpty
              ? null
              : Text(
                  trailingText,
                  style: TextStyle(fontSize: 12, color: accent),
                ),
        ),
        if (openNotice != null) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(
              color: palette.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.schedule_rounded, size: 18, color: palette.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$openNotice，当前不在可预约时段内。',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: palette.labelText,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        VenueCard(padding: const EdgeInsets.all(12), child: content),
      ],
    );
  }
}

/// 日期选择卡片：显示日期标题、星期与可约状态，选中时用主色描边。
class VenueDateChip extends StatelessWidget {
  const VenueDateChip({
    super.key,
    required this.date,
    required this.selected,
    required this.statusLabel,
    required this.onTap,
  });

  final String date;
  final bool selected;
  final String statusLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = venueAccentOf(palette);
    final weekday = venueWeekday(date);
    final subtitle = [
      if (weekday.isNotEmpty) weekday,
      if (statusLabel.isNotEmpty) statusLabel,
    ].join(' · ');
    return Material(
      color: selected ? venueTintOf(palette) : palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? accent : palette.divider,
          width: selected ? 1.3 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                venueDateTitle(date),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: selected ? accent : palette.titleText,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 11,
                  color: selected ? accent : palette.hint,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 场地选择卡片：显示场地名称与地址，选中时高亮。
class VenueResourceChip extends StatelessWidget {
  const VenueResourceChip({
    super.key,
    required this.resource,
    required this.selected,
    required this.onTap,
  });

  final VenueResource resource;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = venueAccentOf(palette);
    return Material(
      color: selected ? venueTintOf(palette) : palette.pageBg,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                resource.name.isNotEmpty ? resource.name : '场地',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? accent : palette.labelText,
                ),
              ),
              if (resource.address.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  resource.address,
                  style: TextStyle(
                    fontSize: 10,
                    color: selected ? accent : palette.hint,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 时段卡片：展示时段名称、状态与剩余名额，供点选或不可用置灰。
class VenueSlotTile extends StatelessWidget {
  const VenueSlotTile({
    super.key,
    required this.slot,
    required this.selected,
    required this.onTap,
  });

  final VenueSlot slot;
  final bool selected;

  /// 为空时表示当前不可点选（非可约状态、不在开放时间或正在提交）。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = venueAccentOf(palette);
    final available = slot.isSelectable && onTap != null;
    final Color background;
    final Color foreground;
    if (selected) {
      background = accent.withValues(alpha: 0.13);
      foreground = accent;
    } else if (available) {
      background = palette.pageBg;
      foreground = palette.titleText;
    } else {
      background = palette.rowDivider;
      foreground = palette.hint;
    }
    final status = StringBuffer(slot.statusText);
    if (slot.isSelectable && slot.remaining > 1) {
      status.write(' · 余${slot.remaining}');
    }
    if (slot.isPaid) {
      status.write(' · ¥${slot.price!.toStringAsFixed(0)}');
    }
    return Semantics(
      button: true,
      selected: selected,
      enabled: available,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: selected ? accent : Colors.transparent,
            width: 1.3,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: available ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  slot.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  status.toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: selected
                        ? accent
                        : (available ? palette.labelText : palette.hint),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 预约页底部提交栏：展示已选时段摘要与确认预约按钮。
class VenueSubmitBar extends StatelessWidget {
  const VenueSubmitBar({
    super.key,
    required this.controller,
    required this.onTap,
  });

  final VenueBookingController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final selected = controller.selectedSlots;
    final max = controller.rules.maxSlotsOnce;
    final summary = selected.isEmpty
        ? (max != null ? '请选择预约时段（最多 $max 个）' : '请选择预约时段')
        : '已选 ${selected.length} 个时段：'
              '${selected.map((slot) => slot.displayRange).join('、')}';
    return VenueBottomActionBar(
      summary: summary,
      label: controller.submitting ? '正在提交…' : '确认预约',
      onPressed: controller.canSubmit ? onTap : null,
      color: venueAccentOf(palette),
    );
  }
}

/// 确认弹窗中的单行信息（标签 + 值）。
class VenueInfoRow extends StatelessWidget {
  const VenueInfoRow({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 48,
            child: Text(
              label,
              style: TextStyle(fontSize: 13, color: palette.hint),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: palette.titleText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 场地详情底部面板：展示场地名称、地址、容纳人数与说明文字。
class VenueResourceDetailSheet extends StatelessWidget {
  const VenueResourceDetailSheet({super.key, required this.info});

  final VenueResourceDetail info;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = venueAccentOf(palette);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              info.name.isNotEmpty ? info.name : '场地详情',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: palette.titleText,
              ),
            ),
            if (info.address.isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.place_outlined, size: 18, color: accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      info.address,
                      style: TextStyle(fontSize: 13, color: palette.labelText),
                    ),
                  ),
                ],
              ),
            ],
            if (info.capacity case final capacity? when capacity > 0) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.groups_outlined, size: 18, color: accent),
                  const SizedBox(width: 6),
                  Text(
                    '可容纳 $capacity 人',
                    style: TextStyle(fontSize: 13, color: palette.labelText),
                  ),
                ],
              ),
            ],
            if (info.description.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                info.description,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  color: palette.labelText,
                ),
              ),
            ],
            if (info.detail.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                info.detail,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  color: palette.labelText,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
