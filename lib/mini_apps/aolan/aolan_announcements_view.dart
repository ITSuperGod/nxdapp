import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_snack_bar.dart';
import '../../core/colors.dart';
import '../../core/navigation/app_page.dart';
import 'aolan_announcement_detail_page.dart';
import 'aolan_controller.dart';
import 'aolan_models.dart';
import 'aolan_widgets.dart';

/// 公告通知：分类、年度筛选、分页与正文详情。
class AolanAnnouncementsView extends StatelessWidget {
  const AolanAnnouncementsView({super.key, required this.controller});

  final AolanController controller;

  Future<void> _openDetail(
    BuildContext context,
    AolanAnnouncementItem item,
  ) async {
    final url = item.detailUrl;
    if (url == null || url.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(AppSnackBar(content: const Text('这条公告没有可打开的详情链接')));
      return;
    }
    await Navigator.of(context).push<void>(
      AppPageRoute<void>(
        builder: (_) =>
            AolanAnnouncementDetailPage(controller: controller, item: item),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final c = controller;
    return RefreshIndicator(
      color: palette.accent,
      onRefresh: () => c.loadAnnouncements(force: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
        children: [
          _buildFilters(context, c, palette),
          if (c.announcementsLoading && c.announcements.isNotEmpty) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                minHeight: 3,
                color: palette.accent,
                backgroundColor: palette.divider,
              ),
            ),
          ],
          if (c.announcementsError != null && c.announcements.isNotEmpty) ...[
            const SizedBox(height: 10),
            AolanInlineError(
              message: c.announcementsError!,
              onRetry: () => unawaited(c.loadAnnouncements(force: true)),
            ),
          ],
          const SizedBox(height: 12),
          ..._buildContent(context, c, palette),
        ],
      ),
    );
  }

  Widget _buildFilters(
    BuildContext context,
    AolanController c,
    AppPalette palette,
  ) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.tune_rounded, size: 17, color: palette.labelText),
              const SizedBox(width: 6),
              Text(
                '公告筛选',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: palette.titleText,
                ),
              ),
              const Spacer(),
              if (c.years.isNotEmpty)
                Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: palette.pageBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: palette.divider),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: c.years.contains(c.selectedYear)
                          ? c.selectedYear
                          : null,
                      isDense: true,
                      borderRadius: BorderRadius.circular(12),
                      dropdownColor: palette.surface,
                      icon: const Icon(Icons.expand_more_rounded, size: 18),
                      style: TextStyle(
                        fontSize: 13.5,
                        color: palette.titleText,
                      ),
                      items: [
                        for (final year in c.years)
                          DropdownMenuItem<String>(
                            value: year,
                            child: Text(year),
                          ),
                      ],
                      onChanged: c.announcementsLoading
                          ? null
                          : (value) {
                              if (value != null) {
                                unawaited(c.selectAnnouncementYear(value));
                              }
                            },
                    ),
                  ),
                ),
            ],
          ),
          if (c.categories.isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 38,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: c.categories.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final category = c.categories[index];
                  final selected = category.label == c.selectedCategory;
                  return ChoiceChip(
                    label: Text(category.label),
                    selected: selected,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onSelected: c.announcementsLoading
                        ? null
                        : (value) {
                            if (!selected) {
                              unawaited(
                                c.selectAnnouncementCategory(category.label),
                              );
                            }
                          },
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildContent(
    BuildContext context,
    AolanController c,
    AppPalette palette,
  ) {
    if (c.announcements.isEmpty) {
      if (c.announcementsLoading) {
        return const [
          Padding(
            padding: EdgeInsets.symmetric(vertical: 64),
            child: AolanLoadingView(label: '正在加载公告…'),
          ),
        ];
      }
      if (c.announcementsError != null) {
        return [
          AolanStateView(
            icon: Icons.cloud_off_rounded,
            title: '公告加载失败',
            message: c.announcementsError,
            actionLabel: '重试',
            onAction: () => unawaited(c.loadAnnouncements(force: true)),
          ),
        ];
      }
      return const [
        AolanStateView(
          icon: Icons.campaign_outlined,
          title: '暂无公告',
          message: '当前分类和年度下没有公告，可以切换年度或分类再看看。',
        ),
      ];
    }
    final widgets = <Widget>[
      Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: palette.divider),
        ),
        child: Column(
          children: [
            for (var i = 0; i < c.announcements.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  indent: 14,
                  endIndent: 14,
                  color: palette.rowDivider,
                ),
              _AnnouncementTile(
                item: c.announcements[i],
                onTap: () =>
                    unawaited(_openDetail(context, c.announcements[i])),
              ),
            ],
          ],
        ),
      ),
    ];
    if (c.announcementTotalPages > 1) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: !c.announcementsLoading && c.announcementPage > 1
                    ? () => unawaited(c.previousAnnouncementPage())
                    : null,
                icon: const Icon(Icons.chevron_left_rounded, size: 18),
                label: const Text('上一页'),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '第 ${c.announcementPage} / ${c.announcementTotalPages} 页',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: palette.titleText,
                      ),
                    ),
                    if (c.announcementTotalCount != null)
                      Text(
                        '共 ${c.announcementTotalCount} 条',
                        style: TextStyle(fontSize: 11.5, color: palette.hint),
                      ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed:
                    !c.announcementsLoading &&
                        c.announcementPage < c.announcementTotalPages
                    ? () => unawaited(c.nextAnnouncementPage())
                    : null,
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.chevron_right_rounded, size: 18),
                label: const Text('下一页'),
              ),
            ],
          ),
        ),
      );
    }
    return widgets;
  }
}

class _AnnouncementTile extends StatelessWidget {
  const _AnnouncementTile({required this.item, required this.onTap});

  final AolanAnnouncementItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                item.title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.4,
                  fontWeight: FontWeight.w500,
                  color: palette.titleText,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                item.date,
                style: TextStyle(fontSize: 12, color: palette.hint),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
