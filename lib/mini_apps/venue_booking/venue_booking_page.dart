import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_snack_bar.dart';
import '../../core/colors.dart';
import '../../core/logging/app_log.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/navigation/app_page.dart';
import 'venue_booking_controller.dart';
import 'venue_booking_detail_page.dart';
import 'venue_booking_mine_detail_page.dart';
import 'venue_booking_models.dart';
import 'venue_booking_widgets.dart';

/// 场馆预约主页面：顶部两个页签，「场馆」列表与「我的预约」。
///
/// 登录复用统一门户凭据；未绑定时整页显示绑定引导。从场馆页预约成功后，
/// 自动切到「我的预约」并刷新列表。
class VenueBookingPage extends StatefulWidget {
  const VenueBookingPage({super.key, this.listController, this.mineController});

  /// 可注入的场馆列表控制器，默认使用内置 HTTP 网关。
  final VenueListController? listController;

  /// 可注入的我的预约控制器，默认使用内置 HTTP 网关。
  final VenueMineController? mineController;

  @override
  State<VenueBookingPage> createState() => _VenueBookingPageState();
}

class _VenueBookingPageState extends State<VenueBookingPage>
    with SingleTickerProviderStateMixin {
  static final _log = AppLog.logger('venue_booking.page');

  late final VenueListController _list;
  late final VenueMineController _mine;
  late final bool _ownsList;
  late final bool _ownsMine;
  late final TabController _tabs;
  bool _booting = true;

  @override
  void initState() {
    super.initState();
    _ownsList = widget.listController == null;
    _ownsMine = widget.mineController == null;
    _list = widget.listController ?? VenueListController();
    _mine = widget.mineController ?? VenueMineController();
    _tabs = TabController(length: 2, vsync: this);
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    try {
      await _list.checkBinding();
    } catch (error, stackTrace) {
      _log.warning('bootstrap_failed', error: error, stackTrace: stackTrace);
    }
    if (!mounted) return;
    setState(() => _booting = false);
    if (_list.portalBound) {
      unawaited(_list.refresh());
      unawaited(_mine.refresh());
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    if (_ownsList) _list.dispose();
    if (_ownsMine) _mine.dispose();
    super.dispose();
  }

  Future<void> _goBindPortal() async {
    await AppNavigation.push(context, '/portal-bind');
    if (!mounted) return;
    final wasBound = _list.portalBound;
    await _list.recheckPortal();
    if (!mounted) return;
    if (!wasBound && _list.portalBound) {
      unawaited(_mine.refresh());
    }
  }

  Future<void> _openVenue(VenueSummary venue) async {
    final viewMine = await Navigator.of(context).push<bool>(
      AppPageRoute<bool>(
        builder: (_) =>
            VenueBookingDetailPage(eventId: venue.id, eventName: venue.name),
      ),
    );
    if (!mounted || viewMine != true) return;
    _tabs.animateTo(1);
    await _mine.refresh();
  }

  Future<void> _openMineDetail(VenueMineRecord record) async {
    final changed = await Navigator.of(context).push<bool>(
      AppPageRoute<bool>(
        builder: (_) =>
            VenueMineDetailPage(bookMineId: record.id, initial: record),
      ),
    );
    if (!mounted || changed != true) return;
    await _mine.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = venueAccentOf(palette);
    return ListenableBuilder(
      listenable: _list,
      builder: (context, _) {
        final bound = _list.portalBound;
        final showTabs = bound && !_booting;
        return Scaffold(
          backgroundColor: palette.pageBg,
          appBar: AppBar(
            title: const Text('场馆预约'),
            actions: [
              if (showTabs)
                IconButton(
                  tooltip: '刷新',
                  onPressed: () {
                    final index = _tabs.index;
                    if (index == 0) {
                      unawaited(_list.refresh());
                    } else {
                      unawaited(_mine.refresh());
                    }
                  },
                  icon: const Icon(Icons.refresh_rounded),
                ),
            ],
            bottom: showTabs
                ? TabBar(
                    controller: _tabs,
                    indicatorColor: accent,
                    labelColor: accent,
                    tabs: const [
                      Tab(text: '场馆'),
                      Tab(text: '我的预约'),
                    ],
                  )
                : null,
          ),
          body: _booting
              ? const VenueStateView(
                  icon: Icons.sports_tennis_rounded,
                  message: '正在准备场馆预约…',
                  loading: true,
                )
              : !bound
              ? VenuePortalGuide(onTap: () => unawaited(_goBindPortal()))
              : TabBarView(
                  controller: _tabs,
                  children: [
                    _VenueListTab(controller: _list, onOpenVenue: _openVenue),
                    _VenueMineTab(
                      controller: _mine,
                      onOpenDetail: _openMineDetail,
                    ),
                  ],
                ),
        );
      },
    );
  }
}

// ==================== 场馆列表 ====================

class _VenueListTab extends StatelessWidget {
  const _VenueListTab({required this.controller, required this.onOpenVenue});

  final VenueListController controller;
  final ValueChanged<VenueSummary> onOpenVenue;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final venues = c.venues;
        final mainVenues = c.mainVenues;
        final jinlingVenues = c.jinlingVenues;
        if (!c.loaded && c.loading) {
          return const VenueStateView(
            icon: Icons.sports_tennis_rounded,
            message: '正在加载场馆列表…',
            loading: true,
          );
        }
        if (c.error != null && venues.isEmpty) {
          return VenueStateView(
            icon: Icons.error_outline_rounded,
            message: c.error ?? '加载场馆失败',
            actionLabel: '重试',
            onAction: () => unawaited(c.refresh()),
            isError: true,
          );
        }
        if (c.loaded && venues.isEmpty) {
          return VenueStateView(
            icon: Icons.event_busy_rounded,
            message: '暂无可预约场馆',
            secondary: '学校平台暂时没有开放体育场馆预约。',
            actionLabel: '刷新',
            onAction: () => unawaited(c.refresh()),
          );
        }
        return RefreshIndicator(
          onRefresh: c.refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              const _VenueTip(),
              if (mainVenues.isNotEmpty) ...[
                const SizedBox(height: 16),
                const VenueSectionTitle('主校区'),
                for (final venue in mainVenues)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _VenueTile(
                      venue: venue,
                      onTap: () => onOpenVenue(venue),
                    ),
                  ),
              ],
              if (jinlingVenues.isNotEmpty) ...[
                const SizedBox(height: 8),
                const VenueSectionTitle('金牛湖园区'),
                for (final venue in jinlingVenues)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _VenueTile(
                      venue: venue,
                      onTap: () => onOpenVenue(venue),
                    ),
                  ),
              ],
              const SizedBox(height: 6),
              Text(
                '场馆信息与预约记录来自学校场馆预约平台，开放时间与规则以平台为准。',
                style: TextStyle(
                  fontSize: 11,
                  height: 1.5,
                  color: AppPalette.of(context).hint,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _VenueTip extends StatelessWidget {
  const _VenueTip();

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = venueAccentOf(palette);
    return VenueCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: accent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '选择场馆后查看可预约日期和场地时段，每次可预约的时段数量以场馆规则为准。',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: palette.labelText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VenueTile extends StatelessWidget {
  const _VenueTile({required this.venue, required this.onTap});

  final VenueSummary venue;
  final VoidCallback onTap;

  IconData get _icon {
    if (venue.name.contains('羽毛球') || venue.name.contains('乒乓')) {
      return Icons.sports_tennis_rounded;
    }
    if (venue.name.contains('台球')) return Icons.sports_esports_rounded;
    return Icons.sports_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = venueAccentOf(palette);
    return VenueCard(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: venueTintOf(palette),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(_icon, color: accent, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      venue.name,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: palette.titleText,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '查看可预约日期、场地与时段',
                      style: TextStyle(fontSize: 12, color: palette.hint),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: palette.chevron),
            ],
          ),
        ),
      ),
    );
  }
}

// ==================== 我的预约 ====================

class _VenueMineTab extends StatelessWidget {
  const _VenueMineTab({required this.controller, required this.onOpenDetail});

  final VenueMineController controller;
  final ValueChanged<VenueMineRecord> onOpenDetail;

  Future<void> _loadMore(BuildContext context) async {
    final error = await controller.loadMore();
    if (error == null || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      AppSnackBar(tone: AppSnackBarTone.error, content: Text(error)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final items = c.items;
        if (!c.loaded && c.loading) {
          return const VenueStateView(
            icon: Icons.event_note_rounded,
            message: '正在加载预约记录…',
            loading: true,
          );
        }
        if (c.error != null && items.isEmpty) {
          return VenueStateView(
            icon: Icons.error_outline_rounded,
            message: c.error ?? '加载我的预约失败',
            actionLabel: '重试',
            onAction: () => unawaited(c.refresh()),
            isError: true,
          );
        }
        if (c.loaded && items.isEmpty) {
          return VenueStateView(
            icon: Icons.event_available_rounded,
            message: '还没有预约记录',
            secondary: '在「场馆」里预约成功后，可以在这里查看详情或取消预约。',
            actionLabel: '刷新',
            onAction: () => unawaited(c.refresh()),
          );
        }
        return RefreshIndicator(
          onRefresh: c.refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _MineRecordTile(
                    record: item,
                    onTap: () => onOpenDetail(item),
                  ),
                ),
              if (c.hasMore)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Center(
                    child: c.loadingMore
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          )
                        : TextButton(
                            onPressed: () => unawaited(_loadMore(context)),
                            child: const Text('加载更多'),
                          ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _MineRecordTile extends StatelessWidget {
  const _MineRecordTile({required this.record, required this.onTap});

  final VenueMineRecord record;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return VenueCard(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          child: VenueMineRecordSummary(record: record),
        ),
      ),
    );
  }
}
