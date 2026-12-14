import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_snack_bar.dart';
import '../../core/colors.dart';
import '../../core/ui/app_bottom_sheet.dart';
import '../../core/ui/miuix_dialog.dart';
import 'venue_booking_controller.dart';
import 'venue_booking_detail_widgets.dart';
import 'venue_booking_models.dart';
import 'venue_booking_widgets.dart';

/// 单个场馆的预约页：场馆说明、日期选择、场地选择、时段选择与提交预约。
///
/// 预约成功后弹出结果提示，点「查看我的预约」以 `true` 结束本页，由主页面
/// 切换到「我的预约」页签并刷新列表。
class VenueBookingDetailPage extends StatefulWidget {
  const VenueBookingDetailPage({
    super.key,
    required this.eventId,
    this.eventName = '',
    this.controller,
    this.autoLoad = true,
  });

  final String eventId;

  /// 从场馆列表带来的名称，详情加载完成前用于标题占位。
  final String eventName;

  /// 可注入的控制器，默认按 [eventId] 新建。
  final VenueBookingController? controller;

  /// 进入页面时是否自动加载；注入已准备好的控制器做测试时可设为 `false`。
  final bool autoLoad;

  @override
  State<VenueBookingDetailPage> createState() => _VenueBookingDetailPageState();
}

class _VenueBookingDetailPageState extends State<VenueBookingDetailPage> {
  late final VenueBookingController _c;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _c =
        widget.controller ??
        VenueBookingController(
          eventId: widget.eventId,
          eventName: widget.eventName,
        );
    if (widget.autoLoad) unawaited(_c.load());
  }

  @override
  void dispose() {
    if (_ownsController) _c.dispose();
    super.dispose();
  }

  void _showTip(String text, {AppSnackBarTone tone = AppSnackBarTone.info}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(AppSnackBar(tone: tone, content: Text(text)));
  }

  Future<void> _refresh() async {
    if (_c.submitting) return;
    if (_c.detail == null) {
      await _c.load();
    } else {
      await _c.reloadCurrent();
    }
  }

  void _toggleSlot(VenueSlot slot) {
    final notice = _c.toggleSlot(slot);
    if (notice != null) _showTip(notice, tone: AppSnackBarTone.warning);
  }

  Future<void> _showResourceDetail() async {
    final resourceId = _c.selectedResourceId;
    if (resourceId == null || _c.detailLoading) return;
    final error = await _c.loadResourceDetail();
    if (!mounted) return;
    if (error != null) {
      _showTip(error, tone: AppSnackBarTone.error);
      return;
    }
    // 请求期间用户可能切换了场地，只展示仍与当前选择一致的详情。
    final info = _c.resourceDetail;
    if (info == null || _c.selectedResourceId != resourceId) return;
    final palette = AppPalette.of(context);
    await showAppModalBottomSheet<void>(
      context: context,
      backgroundColor: palette.surface,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => VenueResourceDetailSheet(info: info),
    );
  }

  Future<void> _confirmSubmit() async {
    if (!_c.canSubmit) return;
    final date = _c.selectedDate;
    final resource = _c.selectedResource;
    final slots = _c.selectedSlots;
    if (date == null || resource == null || slots.isEmpty) return;
    final okay = await showMiuixConfirmDialog(
      context,
      title: '确认预约信息',
      confirmLabel: '确认预约',
      cancelLabel: '再想想',
      confirmKey: const Key('venue_submit_confirm'),
      cancelKey: const Key('venue_submit_cancel'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          VenueInfoRow(label: '场馆', value: _c.title),
          VenueInfoRow(label: '场地', value: resource.name),
          VenueInfoRow(label: '日期', value: _dateLabel(date)),
          VenueInfoRow(
            label: '时段',
            value: slots.map((slot) => slot.displayRange).join('、'),
          ),
          VenueInfoRow(label: '数量', value: '${slots.length} 个时段'),
        ],
      ),
    );
    if (!okay || !mounted) return;
    final error = await _c.submitBooking();
    if (!mounted) return;
    if (error != null) {
      _showTip(error, tone: AppSnackBarTone.error);
      return;
    }
    final viewMine = await showMiuixConfirmDialog(
      context,
      title: '预约成功',
      message: '您已预约成功！',
      confirmLabel: '查看我的预约',
      cancelLabel: '继续预约',
      confirmKey: const Key('venue_success_view_mine'),
      cancelKey: const Key('venue_success_continue'),
    );
    if (!mounted) return;
    if (viewMine) Navigator.of(context).pop(true);
  }

  String _dateLabel(String date) {
    final weekday = venueWeekday(date);
    final title = venueDateTitle(date);
    return weekday.isEmpty ? title : '$title $weekday';
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) {
        final c = _c;
        return Scaffold(
          backgroundColor: palette.pageBg,
          appBar: AppBar(
            title: Text(c.title),
            actions: [
              if (!c.initialLoading && c.detail != null)
                IconButton(
                  tooltip: '刷新',
                  onPressed: c.submitting ? null : () => unawaited(_refresh()),
                  icon: const Icon(Icons.refresh_rounded),
                ),
            ],
          ),
          body: _buildBody(context, c),
          bottomNavigationBar: c.detail != null && c.error == null
              ? VenueSubmitBar(controller: c, onTap: _confirmSubmit)
              : null,
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, VenueBookingController c) {
    final detail = c.detail;
    if (c.initialLoading && detail == null) {
      return const VenueStateView(
        icon: Icons.sports_tennis_rounded,
        message: '正在加载场馆信息…',
        loading: true,
      );
    }
    if (detail == null) {
      return VenueStateView(
        icon: Icons.error_outline_rounded,
        message: c.error ?? '加载场馆信息失败',
        actionLabel: '重试',
        onAction: () => unawaited(_refresh()),
        isError: true,
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: c.submitting
            ? const NeverScrollableScrollPhysics()
            : const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          for (final notice in detail.announcements) ...[
            VenueAnnouncementCard(announcement: notice),
            const SizedBox(height: 10),
          ],
          VenueOverviewCard(detail: detail, controller: c),
          const SizedBox(height: 16),
          VenueDateSection(controller: c),
          const SizedBox(height: 16),
          VenueResourceSection(
            controller: c,
            onShowResourceDetail: () => unawaited(_showResourceDetail()),
          ),
          const SizedBox(height: 16),
          VenueSlotSection(controller: c, onToggleSlot: _toggleSlot),
        ],
      ),
    );
  }
}
