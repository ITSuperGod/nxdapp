import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_snack_bar.dart';
import '../../core/colors.dart';
import '../../core/navigation/app_page.dart';
import 'canteen_api.dart';
import 'canteen_controller.dart';
import 'canteen_detail_page.dart';
import 'canteen_flip_card.dart';
import 'canteen_location_picker.dart';
import 'canteen_models.dart';
import 'canteen_submit_page.dart';
import 'canteen_widgets.dart';

/// 「吃什么」食堂小程序主页面。
///
/// 包含搜索、分层地点筛选、排序、3D 随机翻牌、食堂列表与推荐入口；
/// 所有数据来自第三方公开接口，不携带门户身份信息。
class CanteenPage extends StatefulWidget {
  const CanteenPage({super.key, this.controller});

  /// 可注入独立控制器；默认创建并持有自己的控制器。
  final CanteenController? controller;

  @override
  State<CanteenPage> createState() => _CanteenPageState();
}

class _CanteenPageState extends State<CanteenPage> {
  late final CanteenController _controller;
  late final bool _ownsController;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? CanteenController();
    unawaited(_controller.ensureStarted());
  }

  @override
  void dispose() {
    _search.dispose();
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  void _showMessage(
    String message, {
    AppSnackBarTone tone = AppSnackBarTone.info,
  }) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(AppSnackBar(tone: tone, content: Text(message)));
  }

  Future<void> _openDetail(CanteenItem item) async {
    await Navigator.of(context).push<void>(
      AppPageRoute<void>(
        builder: (_) =>
            CanteenDetailPage(controller: _controller, itemId: item.id),
      ),
    );
  }

  Future<void> _openSubmit() async {
    final changed = await Navigator.of(context).push<bool>(
      AppPageRoute<bool>(
        builder: (_) => CanteenSubmitPage(controller: _controller),
      ),
    );
    if (!mounted || changed != true) return;
    unawaited(_controller.refresh());
  }

  Future<void> _pickLocation() async {
    var meta = _controller.meta;
    if (meta == null) {
      try {
        meta = await _controller.ensureMeta();
      } on CanteenException catch (error) {
        _showMessage(error.message, tone: AppSnackBarTone.error);
        return;
      } catch (_) {
        _showMessage('地点信息加载失败，请稍后重试', tone: AppSnackBarTone.error);
        return;
      }
    }
    if (!mounted) return;
    final selection = await showCanteenLocationPicker(
      context: context,
      meta: meta,
      selectedArea: _controller.area,
      selectedSpot: _controller.spot,
      allowAll: true,
    );
    if (!mounted || selection == null) return;
    await _controller.setLocation(selection.area, selection.spot);
  }

  void _clearFilters() {
    FocusScope.of(context).unfocus();
    _search.clear();
    unawaited(_controller.clearFilters());
  }

  void _clearQuery() {
    _search.clear();
    setState(() {});
    unawaited(_controller.clearQuery());
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = canteenAccentOf(palette);
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final c = _controller;
        return Scaffold(
          backgroundColor: palette.pageBg,
          appBar: AppBar(
            title: const Text('吃什么'),
            actions: [
              IconButton(
                tooltip: '刷新',
                onPressed: c.loading ? null : () => unawaited(c.refresh()),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          floatingActionButton: c.items.isEmpty
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => unawaited(_openSubmit()),
                  backgroundColor: accent,
                  foregroundColor: canteenOnAccentOf(context),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('推荐食堂'),
                ),
          body: RefreshIndicator(
            color: accent,
            onRefresh: c.refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                16,
                12,
                16,
                96 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                _buildSearchBar(context, c),
                const SizedBox(height: 10),
                _buildFilterRow(context, c),
                const SizedBox(height: 10),
                _buildSortRow(context, c),
                if (c.loading && c.items.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      minHeight: 3,
                      color: accent,
                      backgroundColor: palette.divider,
                    ),
                  ),
                ],
                if (c.error != null && c.items.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _StaleBanner(
                    message: c.error!,
                    onRetry: () => unawaited(c.refresh()),
                  ),
                ],
                const SizedBox(height: 14),
                ..._buildContent(context, c),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSearchBar(BuildContext context, CanteenController c) {
    final palette = AppPalette.of(context);
    return TextField(
      controller: _search,
      textInputAction: TextInputAction.search,
      onChanged: (value) {
        setState(() {});
        unawaited(c.setQuery(value));
      },
      decoration: InputDecoration(
        hintText: '搜索食堂名称、描述或地点',
        prefixIcon: const Icon(Icons.search_rounded, size: 21),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: '清空搜索',
                onPressed: _clearQuery,
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
        filled: true,
        fillColor: palette.surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.divider),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: palette.divider),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: canteenAccentOf(palette), width: 1.4),
        ),
      ),
    );
  }

  Widget _buildFilterRow(BuildContext context, CanteenController c) {
    final palette = AppPalette.of(context);
    final accent = canteenAccentOf(palette);
    final filtered = c.area.isNotEmpty;
    return Row(
      children: [
        Expanded(
          child: Material(
            color: filtered ? canteenTintOf(palette) : palette.surface,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => unawaited(_pickLocation()),
              child: Container(
                height: 42,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: filtered
                        ? accent.withValues(alpha: 0.45)
                        : palette.divider,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.place_rounded, size: 18, color: accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        c.locationLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: filtered ? accent : palette.labelText,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.expand_more_rounded,
                      size: 19,
                      color: filtered ? accent : palette.hint,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (c.hasActiveFilters) ...[
          const SizedBox(width: 6),
          IconButton(
            tooltip: '清空筛选',
            onPressed: _clearFilters,
            style: IconButton.styleFrom(
              backgroundColor: palette.surface,
              side: BorderSide(color: palette.divider),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: Icon(
              Icons.filter_alt_off_rounded,
              size: 19,
              color: palette.labelText,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSortRow(BuildContext context, CanteenController c) {
    final palette = AppPalette.of(context);
    final accent = canteenAccentOf(palette);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final sort in CanteenSort.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(sort.label),
                    selected: c.sort == sort,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    selectedColor: canteenTintOf(palette),
                    backgroundColor: palette.surface,
                    side: BorderSide(
                      color: c.sort == sort
                          ? accent.withValues(alpha: 0.45)
                          : palette.divider,
                    ),
                    labelStyle: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: c.sort == sort ? accent : palette.labelText,
                    ),
                    onSelected: (_) => unawaited(c.setSort(sort)),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text(
              c.loading ? '正在更新…' : '共 ${c.total} 家已通过审核',
              style: TextStyle(fontSize: 12.5, color: palette.hint),
            ),
            const Spacer(),
            if (c.hasActiveFilters)
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: _clearFilters,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  child: Text(
                    '清空筛选',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: accent,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  List<Widget> _buildContent(BuildContext context, CanteenController c) {
    final items = c.items;
    if (items.isEmpty) {
      if (c.loading) {
        return const [
          _StateBox(
            icon: Icons.ramen_dining_rounded,
            title: '正在看看有什么好吃的…',
            subtitle: '正在加载食堂列表与地点信息',
            loading: true,
          ),
        ];
      }
      if (c.error != null) {
        return [
          _StateBox(
            icon: Icons.cloud_off_rounded,
            title: c.error!,
            subtitle: '请检查网络连接后重试',
            isError: true,
            actionLabel: '重试',
            onAction: () => unawaited(c.refresh()),
          ),
        ];
      }
      if (c.hasActiveFilters) {
        return [
          _StateBox(
            icon: Icons.search_off_rounded,
            title: '没有找到符合条件的食堂',
            subtitle: '换个关键词或地点试试',
            actionLabel: '清空筛选',
            onAction: _clearFilters,
          ),
        ];
      }
      return [
        _StateBox(
          icon: Icons.storefront_rounded,
          title: '还没有同学分享食堂',
          subtitle: '来推荐第一家吧，审核通过后大家都能看到',
          actionLabel: '推荐食堂',
          onAction: () => unawaited(_openSubmit()),
        ),
      ];
    }
    return [
      CanteenFlipCard(
        items: items,
        resetVersion: c.flipResetVersion,
        remaining: c.flipRemaining,
        onPick: c.pickFlipItem,
        onOpen: (item) => unawaited(_openDetail(item)),
      ),
      const SizedBox(height: 18),
      CanteenSectionTitle('食堂列表', trailing: '${items.length} 家'),
      const SizedBox(height: 10),
      for (final item in items)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _CanteenListCard(
            item: item,
            myRating: c.ratingOf(item.id),
            onTap: () => unawaited(_openDetail(item)),
          ),
        ),
      const SizedBox(height: 4),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.lock_outline_rounded,
            size: 14,
            color: AppPalette.of(context).hint,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              '内容由同学匿名分享，仅供参考',
              style: TextStyle(
                fontSize: 12,
                color: AppPalette.of(context).hint,
              ),
            ),
          ),
        ],
      ),
    ];
  }
}

// ==================== 列表卡片与状态 ====================

class _CanteenListCard extends StatelessWidget {
  const _CanteenListCard({
    required this.item,
    required this.myRating,
    required this.onTap,
  });

  final CanteenItem item;
  final int? myRating;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final cover = item.coverPhoto;
    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: palette.divider.withValues(alpha: 0.75)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 92,
                  height: 108,
                  child: cover == null
                      ? const CanteenImageFallback(iconSize: 28)
                      : CanteenImage(
                          path: cover,
                          semanticLabel: '${item.name} 封面',
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: palette.titleText,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 5),
                    CanteenLocationPill(item.locationLabel),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        CanteenStars(average: item.rating.average, size: 13.5),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            item.rating.count > 0
                                ? '${item.rating.average.toStringAsFixed(1)}（${item.rating.count}）'
                                : '暂无评分',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: palette.labelText,
                            ),
                          ),
                        ),
                        if (myRating != null) ...[
                          const SizedBox(width: 6),
                          Text(
                            '我评了 $myRating 星',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: canteenAccentOf(palette),
                            ),
                          ),
                        ],
                        const Spacer(),
                        Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 13.5,
                          color: palette.hint,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          '${item.comments.length}',
                          style: TextStyle(fontSize: 12, color: palette.hint),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      item.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: palette.labelText,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StaleBanner extends StatelessWidget {
  const _StaleBanner({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Material(
      color: palette.warning.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onRetry,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            children: [
              Icon(Icons.wifi_off_rounded, size: 17, color: palette.warning),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$message · 已显示上次内容，点击重试',
                  style: TextStyle(fontSize: 12.5, color: palette.labelText),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StateBox extends StatelessWidget {
  const _StateBox({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.loading = false,
    this.isError = false,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool loading;
  final bool isError;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = canteenAccentOf(palette);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 16),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: canteenTintOf(palette, alpha: palette.isDark ? 0.16 : 0.1),
              shape: BoxShape.circle,
            ),
            child: loading
                ? Padding(
                    padding: const EdgeInsets.all(22),
                    child: CircularProgressIndicator(
                      strokeWidth: 2.6,
                      color: accent,
                    ),
                  )
                : Icon(
                    icon,
                    size: 34,
                    color: isError ? palette.danger : accent,
                  ),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: palette.titleText,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: palette.hint, height: 1.45),
          ),
          if (actionLabel case final label?) ...[
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onAction,
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: canteenOnAccentOf(context),
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 10,
                ),
              ),
              child: Text(label),
            ),
          ],
        ],
      ),
    );
  }
}
