import 'package:flutter/material.dart';

import '../../core/colors.dart';
import '../../core/ui/app_bottom_sheet.dart';
import 'canteen_models.dart';
import 'canteen_widgets.dart';

/// 分层地点选择结果。
class CanteenLocationSelection {
  /// 创建选择结果；[area] 为空表示「全部地点」。
  const CanteenLocationSelection({required this.area, required this.spot});

  /// 一级区域。
  final String area;

  /// 二级地点；整个区域时为空字符串。
  final String spot;

  /// 用于界面展示的地点文字。
  String get label {
    if (area.isEmpty) return '全部地点';
    return spot.isEmpty ? area : '$area · $spot';
  }
}

/// 打开分层地点选择面板。
///
/// [allowAll] 为 `true` 时用于筛选，可选项包括「全部地点」与「整个区域」；
/// 为 `false` 时用于提交食堂，必须选到具体的区域或细分地点。
Future<CanteenLocationSelection?> showCanteenLocationPicker({
  required BuildContext context,
  required CanteenMeta meta,
  required String selectedArea,
  required String selectedSpot,
  bool allowAll = true,
}) {
  final palette = AppPalette.of(context);
  return showAppModalBottomSheet<CanteenLocationSelection>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: palette.pageBg,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.78,
          child: _CanteenLocationSheet(
            meta: meta,
            selectedArea: selectedArea,
            selectedSpot: selectedSpot,
            allowAll: allowAll,
          ),
        ),
      ),
    ),
  );
}

class _CanteenLocationSheet extends StatefulWidget {
  const _CanteenLocationSheet({
    required this.meta,
    required this.selectedArea,
    required this.selectedSpot,
    required this.allowAll,
  });

  final CanteenMeta meta;
  final String selectedArea;
  final String selectedSpot;
  final bool allowAll;

  @override
  State<_CanteenLocationSheet> createState() => _CanteenLocationSheetState();
}

class _CanteenLocationSheetState extends State<_CanteenLocationSheet> {
  final _search = TextEditingController();
  String _query = '';
  late String _area;

  @override
  void initState() {
    super.initState();
    final locations = widget.meta.locations;
    if (locations.isEmpty) {
      _area = '';
    } else if (locations.any((entry) => entry.area == widget.selectedArea)) {
      _area = widget.selectedArea;
    } else {
      _area = locations.first.area;
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _select(String area, String spot) {
    Navigator.of(context).pop(CanteenLocationSelection(area: area, spot: spot));
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final meta = widget.meta;
    final keyword = _query.trim();
    final hits = [
      for (final hit in meta.search(keyword))
        if (widget.allowAll ||
            !hit.isArea ||
            !(meta.areaNamed(hit.area)?.hasSpots ?? false))
          hit,
    ];
    final locations = meta.locations;
    CanteenLocationArea? active;
    for (final location in locations) {
      if (location.area == _area) {
        active = location;
        break;
      }
    }
    active ??= locations.isEmpty ? null : locations.first;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.allowAll ? '按地点筛选' : '选择食堂地点',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: palette.titleText,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.allowAll ? '先选区域，再选整个区域或具体食堂地点' : '区域下有多个地点时，需要选到具体地点',
                style: TextStyle(fontSize: 12.5, color: palette.hint),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: '搜索区域或地点，例如西老、气象谷',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清空搜索',
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close_rounded),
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
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
            ],
          ),
        ),
        if (keyword.isEmpty) ...[
          SizedBox(
            height: 40,
            child: locations.isEmpty
                ? const SizedBox.shrink()
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: locations.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final location = locations[index];
                      final selected = location.area == active?.area;
                      return ChoiceChip(
                        label: Text('${location.area} (${location.count})'),
                        selected: selected,
                        showCheckmark: false,
                        onSelected: (_) =>
                            setState(() => _area = location.area),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 8),
        ],
        Expanded(
          child: keyword.isNotEmpty
              ? _buildHits(context, hits)
              : _buildOptions(context, active),
        ),
      ],
    );
  }

  Widget _buildHits(BuildContext context, List<CanteenLocationHit> hits) {
    if (hits.isEmpty) {
      return _SheetEmpty(
        icon: Icons.location_off_rounded,
        title: '没有找到「${_query.trim()}」',
        subtitle: widget.allowAll ? '换个关键词试试，或清空后按区域选择' : '换个关键词试试',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
      itemCount: hits.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final hit = hits[index];
        final selected =
            hit.area == widget.selectedArea && hit.spot == widget.selectedSpot;
        return _OptionTile(
          icon: hit.isArea ? Icons.map_rounded : Icons.place_rounded,
          title: hit.isArea
              ? (widget.allowAll && hit.area.isEmpty ? '全部地点' : hit.label)
              : hit.label,
          subtitle: hit.isArea && widget.allowAll
              ? (hit.area.isEmpty ? '不限区域与地点' : '${hit.area} · 整个区域')
              : '${hit.area} · ${hit.count} 家食堂',
          trailingText: '${hit.count} 家',
          selected: selected,
          onTap: () => _select(hit.area, hit.spot),
        );
      },
    );
  }

  Widget _buildOptions(BuildContext context, CanteenLocationArea? location) {
    final palette = AppPalette.of(context);
    if (location == null) {
      return const _SheetEmpty(
        icon: Icons.location_off_rounded,
        title: '暂无地点信息',
        subtitle: '请稍后刷新重试',
      );
    }
    final rows = <Widget>[];
    if (widget.allowAll) {
      rows.add(
        _OptionTile(
          icon: Icons.apps_rounded,
          title: '全部地点',
          subtitle: '不限区域与细分地点',
          trailingText: '${widget.meta.total} 家',
          selected: widget.selectedArea.isEmpty,
          onTap: () => _select('', ''),
        ),
      );
      rows.add(const SizedBox(height: 8));
      rows.add(
        _OptionTile(
          icon: Icons.map_rounded,
          title: '整个${location.area}',
          subtitle: '包含${location.area}下全部地点',
          trailingText: '${location.count} 家',
          selected:
              widget.selectedArea == location.area &&
              widget.selectedSpot.isEmpty,
          onTap: () => _select(location.area, ''),
        ),
      );
      if (location.hasSpots) {
        rows.add(const SizedBox(height: 14));
        rows.add(
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              '${location.area}的细分地点',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: palette.hint,
              ),
            ),
          ),
        );
      }
    }
    if (location.hasSpots) {
      if (!widget.allowAll) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              '${location.area} · 请选择具体地点',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: palette.hint,
              ),
            ),
          ),
        );
      }
      for (final spot in location.spots) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _OptionTile(
              icon: Icons.storefront_rounded,
              title: spot.name,
              subtitle: '${location.area} · ${spot.count} 家食堂',
              trailingText: '${spot.count} 家',
              selected:
                  widget.selectedArea == location.area &&
                  widget.selectedSpot == spot.name,
              onTap: () => _select(location.area, spot.name),
            ),
          ),
        );
      }
    } else if (!widget.allowAll) {
      rows.add(
        _OptionTile(
          icon: Icons.storefront_rounded,
          title: location.area,
          subtitle: '${location.area} · ${location.count} 家食堂',
          trailingText: '${location.count} 家',
          selected: widget.selectedArea == location.area,
          onTap: () => _select(location.area, ''),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
      children: rows,
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailingText,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String trailingText;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = canteenAccentOf(palette);
    return Material(
      color: selected ? canteenTintOf(palette) : palette.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.55)
                  : palette.divider,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: canteenTintOf(palette, alpha: selected ? 0.2 : 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 19, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: palette.titleText,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 12, color: palette.hint),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                trailingText,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? accent : palette.labelText,
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 6),
                Icon(Icons.check_circle_rounded, size: 19, color: accent),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetEmpty extends StatelessWidget {
  const _SheetEmpty({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: palette.hint),
            const SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: palette.titleText,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: palette.hint),
            ),
          ],
        ),
      ),
    );
  }
}
