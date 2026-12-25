import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/colors.dart';
import 'canteen_models.dart';
import 'canteen_widgets.dart';

/// 「今天吃什么」两行两列的 3D 随机翻牌卡片。
///
/// 点任意一张背面朝上的牌，翻开后显示随机食堂；
/// 再次点击已翻开的牌会打开对应详情。翻开次数不受限制，可以随时点
/// 「重新翻牌」把四张牌全部翻回背面。筛选或排序变化时也会自动翻回背面。
class CanteenFlipCard extends StatefulWidget {
  const CanteenFlipCard({
    super.key,
    required this.items,
    required this.resetVersion,
    required this.onPick,
    required this.onOpen,
  });

  /// 当前筛选与排序下的候选食堂。
  final List<CanteenItem> items;

  /// 筛选或排序变化时递增；变化后所有卡片翻回正面。
  final int resetVersion;

  /// 随机抽取下一家；[excludeIds] 是当前已经翻开的食堂编号，尽量避开它们。
  final CanteenItem? Function([Set<int> excludeIds]) onPick;

  /// 点击已翻开卡片，查看对应食堂详情。
  final ValueChanged<CanteenItem> onOpen;

  @override
  State<CanteenFlipCard> createState() => _CanteenFlipCardState();
}

class _CanteenFlipCardState extends State<CanteenFlipCard>
    with TickerProviderStateMixin {
  static const _slotCount = 4;

  final List<AnimationController> _flips = [];
  final List<CanteenItem?> _shown = List<CanteenItem?>.filled(_slotCount, null);
  final List<bool> _busy = List<bool>.filled(_slotCount, false);
  bool _resetting = false;

  @override
  void initState() {
    super.initState();
    for (var i = 0; i < _slotCount; i++) {
      _flips.add(
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 460),
          )
          ..addListener(_onTick)
          ..addStatusListener((status) => _onStatus(i, status)),
      );
    }
  }

  void _onTick() {
    if (!_resetting && mounted) setState(() {});
  }

  void _onStatus(int index, AnimationStatus status) {
    if (status == AnimationStatus.completed && _busy[index] && mounted) {
      setState(() => _busy[index] = false);
    }
  }

  @override
  void didUpdateWidget(covariant CanteenFlipCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.resetVersion != widget.resetVersion) {
      _resetAll(notify: false);
      return;
    }
    for (var i = 0; i < _slotCount; i++) {
      final shown = _shown[i];
      if (shown == null) continue;
      if (!widget.items.any((item) => item.id == shown.id)) {
        _resetting = true;
        try {
          _flips[i]
            ..stop()
            ..value = 0;
        } finally {
          _resetting = false;
        }
        _shown[i] = null;
        _busy[i] = false;
      }
    }
  }

  void _resetAll({bool notify = true}) {
    _resetting = true;
    try {
      for (var i = 0; i < _slotCount; i++) {
        _flips[i]
          ..stop()
          ..value = 0;
        _shown[i] = null;
        _busy[i] = false;
      }
    } finally {
      _resetting = false;
    }
    if (notify && mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final flip in _flips) {
      flip.dispose();
    }
    super.dispose();
  }

  void _handleTap(int index) {
    if (_busy[index] || widget.items.isEmpty) return;
    final current = _shown[index];
    if (current != null) {
      widget.onOpen(current);
      return;
    }
    final exclude = <int>{
      for (final item in _shown)
        if (item != null) item.id,
    };
    final picked = widget.onPick(exclude);
    if (picked == null || !mounted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _resetting = true;
      try {
        _flips[index].value = 1;
      } finally {
        _resetting = false;
      }
      setState(() => _shown[index] = picked);
      return;
    }
    setState(() {
      _shown[index] = picked;
      _busy[index] = true;
    });
    _flips[index].forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final shownCount = _shown.where((item) => item != null).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '今天吃什么？',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: palette.titleText,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '点哪张牌，随机翻一家食堂',
                    style: TextStyle(fontSize: 12.5, color: palette.hint),
                  ),
                ],
              ),
            ),
            if (shownCount > 0)
              TextButton.icon(
                key: const ValueKey('canteen_flip_reset'),
                onPressed: _resetAll,
                style: TextButton.styleFrom(
                  foregroundColor: canteenAccentOf(palette),
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text(
                  '重新翻牌',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 216,
          child: Column(
            children: [
              for (var row = 0; row < 2; row++) ...[
                if (row > 0) const SizedBox(height: 8),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var column = 0; column < 2; column++) ...[
                        if (column > 0) const SizedBox(width: 8),
                        Expanded(
                          child: _buildSlot(context, row * 2 + column),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.touch_app_rounded, size: 14, color: palette.hint),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                shownCount > 0 ? '点已翻开的牌看详情，或点「重新翻牌」全部翻回' : '四张牌都可以翻，不限次数',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: palette.hint),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSlot(BuildContext context, int index) {
    final item = _shown[index];
    final angle = _flips[index].value * math.pi;
    final showBack = item != null && angle > math.pi / 2;
    final perspective = Matrix4.identity()
      ..setEntry(3, 2, 0.0012)
      ..rotateY(angle);
    final label = item == null
        ? '翻开第 ${index + 1} 张牌，随机选一家食堂'
        : '已翻到 ${item.name}，点击查看详情';
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('canteen_flip_slot_$index'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _handleTap(index),
        child: Transform(
          alignment: Alignment.center,
          transform: perspective,
          child: showBack
              ? Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()..rotateY(math.pi),
                  child: _FlipBack(item: item),
                )
              : const _FlipFront(),
        ),
      ),
    );
  }
}

class _FlipFront extends StatelessWidget {
  const _FlipFront();

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = canteenAccentOf(palette);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.divider),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Image.asset(
          'assets/images/canteen_flip_card_back.png',
          fit: BoxFit.cover,
          alignment: Alignment.center,
          errorBuilder: (context, error, stackTrace) => Center(
            child: Icon(Icons.ramen_dining_rounded, size: 28, color: accent),
          ),
        ),
      ),
    );
  }
}

class _FlipBack extends StatelessWidget {
  const _FlipBack({required this.item});

  final CanteenItem item;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final cover = item.coverPhoto;
    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (cover != null)
            CanteenImage(path: cover, fallbackIconSize: 24)
          else
            const CanteenImageFallback(iconSize: 24),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Colors.black87],
                stops: [0.3, 1],
              ),
            ),
          ),
          Positioned(
            left: 7,
            right: 7,
            bottom: 7,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  item.locationLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w500,
                    color: Colors.white70,
                    height: 1.2,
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
