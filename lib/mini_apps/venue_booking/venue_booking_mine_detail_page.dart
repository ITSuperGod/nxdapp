import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_snack_bar.dart';
import '../../core/colors.dart';
import '../../core/ui/miuix_dialog.dart';
import 'venue_booking_controller.dart';
import 'venue_booking_models.dart';
import 'venue_booking_widgets.dart';

/// 我的预约详情页：展示预约信息与场地时段明细，支持取消整条或所选时段。
///
/// 取消成功后以 `true` 结束本页，由上一页刷新「我的预约」列表。
class VenueMineDetailPage extends StatefulWidget {
  const VenueMineDetailPage({
    super.key,
    required this.bookMineId,
    this.initial,
    this.controller,
    this.autoLoad = true,
  });

  /// 预约记录 id（`mine/detail` 的 `bookMineId`）。
  final String bookMineId;

  /// 列表页带过来的摘要，详情加载完成前用于占位。
  final VenueMineRecord? initial;

  /// 可注入的详情控制器，默认按 [bookMineId] 新建。
  final VenueDetailController? controller;

  /// 进入页面时是否自动加载；注入已准备好的控制器做测试时可设为 `false`。
  final bool autoLoad;

  @override
  State<VenueMineDetailPage> createState() => _VenueMineDetailPageState();
}

class _VenueMineDetailPageState extends State<VenueMineDetailPage> {
  late final VenueDetailController _c;
  late final bool _ownsController;
  final Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _c =
        widget.controller ??
        VenueDetailController(bookMineId: widget.bookMineId);
    if (widget.autoLoad) unawaited(_c.load());
  }

  @override
  void dispose() {
    if (_ownsController) _c.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    if (_c.cancelling) return;
    if (_selected.isNotEmpty) setState(() => _selected.clear());
    await _c.load();
  }

  void _toggleSlot(String id) {
    if (_c.cancelling || id.isEmpty) return;
    setState(() {
      if (!_selected.remove(id)) _selected.add(id);
    });
  }

  Future<void> _confirmCancel() async {
    final detail = _c.detail;
    if (detail == null || !detail.canCancel || _c.cancelling) return;
    final ids = _selected.toList(growable: false);
    final okay = await showMiuixConfirmDialog(
      context,
      title: ids.isEmpty ? '取消预约' : '取消所选时段',
      message: ids.isEmpty
          ? '请确认是否取消该记录下的所有预约？'
          : '确定取消选中的 ${ids.length} 个时段吗？',
      confirmLabel: '确认取消',
      cancelLabel: '再想想',
      destructive: true,
      confirmKey: const Key('venue_cancel_confirm'),
      cancelKey: const Key('venue_cancel_abort'),
    );
    if (!okay || !mounted) return;
    final error = await _c.cancel(mineRecordIds: ids.isEmpty ? null : ids);
    if (!mounted) return;
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        AppSnackBar(tone: AppSnackBarTone.error, content: Text(error)),
      );
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop(true);
    messenger.showSnackBar(
      AppSnackBar(tone: AppSnackBarTone.success, content: const Text('取消成功')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) {
        final c = _c;
        final detail = c.detail;
        final label = _selected.isEmpty
            ? '取消预约'
            : '取消所选时段（${_selected.length}）';
        return Scaffold(
          backgroundColor: palette.pageBg,
          appBar: AppBar(
            title: const Text('预约详情'),
            actions: [
              if (!c.loading && detail != null)
                IconButton(
                  tooltip: '刷新',
                  onPressed: c.cancelling ? null : () => unawaited(_reload()),
                  icon: const Icon(Icons.refresh_rounded),
                ),
            ],
          ),
          body: _buildBody(context, c),
          bottomNavigationBar: detail != null && detail.canCancel
              ? VenueBottomActionBar(
                  label: c.cancelling ? '正在取消…' : label,
                  onPressed: c.cancelling ? null : _confirmCancel,
                  color: palette.danger,
                )
              : null,
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, VenueDetailController c) {
    final detail = c.detail;
    if (c.loading && detail == null) {
      return const VenueStateView(
        icon: Icons.event_note_rounded,
        message: '正在加载预约详情…',
        loading: true,
      );
    }
    if (detail == null) {
      return VenueStateView(
        icon: Icons.error_outline_rounded,
        message: c.error ?? '加载预约详情失败',
        actionLabel: '重试',
        onAction: () => unawaited(_reload()),
        isError: true,
      );
    }
    final palette = AppPalette.of(context);
    final mine = detail.mine;
    final activeCount = detail.activeSlotCount;
    final showCheckbox = activeCount > 1;
    return RefreshIndicator(
      onRefresh: _reload,
      child: ListView(
        physics: c.cancelling
            ? const NeverScrollableScrollPhysics()
            : const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          VenueCard(
            padding: const EdgeInsets.all(14),
            child: VenueMineRecordSummary(
              record: mine,
              titleFontSize: 16,
              labelWidth: 64,
              rowSpacing: 8,
            ),
          ),
          const SizedBox(height: 16),
          const VenueSectionTitle('预约明细'),
          if (detail.records.isEmpty)
            VenueCard(
              padding: const EdgeInsets.all(16),
              child: Text(
                '暂无预约明细',
                style: TextStyle(fontSize: 13, color: palette.labelText),
              ),
            )
          else
            for (final record in detail.records) ...[
              _ResourceRecordCard(
                record: record,
                selected: _selected,
                showCheckbox: showCheckbox,
                enabled: !c.cancelling,
                onToggle: _toggleSlot,
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }
}

// ==================== 预约明细卡片 ====================

class _ResourceRecordCard extends StatelessWidget {
  const _ResourceRecordCard({
    required this.record,
    required this.selected,
    required this.showCheckbox,
    required this.enabled,
    required this.onToggle,
  });

  final VenueResourceRecord record;
  final Set<String> selected;
  final bool showCheckbox;
  final bool enabled;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return VenueCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Text(
              record.resourceName.isNotEmpty ? record.resourceName : '预约场地',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: palette.titleText,
              ),
            ),
          ),
          for (final date in record.dateRecords) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Text(
                [
                  if (date.bookDate.isNotEmpty) venueDateTitle(date.bookDate),
                  if (venueWeekday(date.bookDate) case final weekday
                      when weekday.isNotEmpty)
                    weekday,
                ].join(' '),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: palette.hint,
                ),
              ),
            ),
            for (final slot in date.slotRecords)
              _SlotRecordRow(
                slot: slot,
                checked: selected.contains(slot.id),
                showCheckbox:
                    showCheckbox && slot.isCancellable && slot.id.isNotEmpty,
                enabled: enabled,
                onTap: () => onToggle(slot.id),
              ),
          ],
        ],
      ),
    );
  }
}

class _SlotRecordRow extends StatelessWidget {
  const _SlotRecordRow({
    required this.slot,
    required this.checked,
    required this.showCheckbox,
    required this.enabled,
    required this.onTap,
  });

  final VenueSlotRecord slot;
  final bool checked;
  final bool showCheckbox;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final detailParts = <String>[
      if (slot.seatName.isNotEmpty) slot.seatName,
      if (slot.areaName.isNotEmpty) slot.areaName,
    ];
    final subtitle = [
      if (detailParts.isNotEmpty) detailParts.join(' · '),
      if ((slot.bookNum ?? 0) > 1) '×${slot.bookNum}',
    ].join(' ');
    final muted = slot.isCancelled || slot.isUsed != 0;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (showCheckbox)
            SizedBox(
              width: 32,
              height: 32,
              child: Checkbox(
                value: checked,
                onChanged: enabled ? (_) => onTap() : null,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            )
          else
            const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  slot.displayRange.isNotEmpty ? slot.displayRange : '时段',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: muted ? palette.hint : palette.titleText,
                    decoration: slot.isCancelled
                        ? TextDecoration.lineThrough
                        : null,
                    decorationColor: palette.hint,
                  ),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 11, color: palette.hint),
                  ),
                ],
              ],
            ),
          ),
          if (slot.isCancelled)
            VenueStatusPill(label: '已取消', color: palette.hint)
          else if (slot.isUsed != 0)
            VenueStatusPill(label: '已使用', color: palette.labelText),
          const SizedBox(width: 8),
        ],
      ),
    );
    if (!showCheckbox) {
      return Padding(padding: const EdgeInsets.only(right: 6), child: row);
    }
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(8),
        child: Padding(padding: const EdgeInsets.only(right: 6), child: row),
      ),
    );
  }
}
