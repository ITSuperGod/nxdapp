import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/colors.dart';
import 'canteen_models.dart';
import 'canteen_widgets.dart';

/// 「今天吃什么」3D 随机翻牌卡片。
///
/// 正面提示点击翻牌，点击后随机翻到一家食堂；再次点击会先翻回正面，再翻出
/// 下一家（尽量避开上一次结果）。系统关闭动画时直接切换结果。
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

  /// 筛选或排序变化时递增；变化后卡片翻回正面。
  final int resetVersion;

  /// 随机抽取下一家；返回 `null` 表示当前没有可选食堂。
  final CanteenItem? Function() onPick;

  /// 点击结果卡片上的「查看详情」。
  final ValueChanged<CanteenItem> onOpen;

  @override
  State<CanteenFlipCard> createState() => _CanteenFlipCardState();
}

class _CanteenFlipCardState extends State<CanteenFlipCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flip;
  CanteenItem? _shown;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _flip =
        AnimationController(
            vsync: this,
            duration: const Duration(milliseconds: 460),
          )
          ..addListener(_onTick)
          ..addStatusListener(_onStatus);
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _busy && mounted) {
      setState(() => _busy = false);
    }
  }

  @override
  void didUpdateWidget(covariant CanteenFlipCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.resetVersion != widget.resetVersion) {
      _reset();
      return;
    }
    final shown = _shown;
    if (shown != null && !widget.items.any((item) => item.id == shown.id)) {
      _reset();
    }
  }

  void _reset() {
    _flip.stop();
    _flip.value = 0;
    _shown = null;
    _busy = false;
  }

  @override
  void dispose() {
    _flip.dispose();
    super.dispose();
  }

  Future<void> _handleTap() async {
    if (_busy || widget.items.isEmpty) return;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_shown == null) {
      final picked = widget.onPick();
      if (picked == null || !mounted) return;
      if (reduceMotion) {
        setState(() => _shown = picked);
        _flip.value = 1;
        return;
      }
      setState(() {
        _shown = picked;
        _busy = true;
      });
      _flip.forward(from: 0);
      return;
    }
    if (reduceMotion) {
      final picked = widget.onPick();
      if (picked == null || !mounted) return;
      setState(() => _shown = picked);
      _flip.value = 1;
      return;
    }
    // 先翻回正面，再抽一张新牌翻出，避免同一张牌在两个结果之间硬切。
    setState(() => _busy = true);
    try {
      await _flip.reverse();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    final picked = widget.onPick();
    if (picked == null) {
      setState(() => _busy = false);
      return;
    }
    setState(() => _shown = picked);
    _flip.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final angle = _flip.value * math.pi;
    final showBack = _shown != null && angle > math.pi / 2;
    final perspective = Matrix4.identity()
      ..setEntry(3, 2, 0.0012)
      ..rotateY(angle);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: _shown == null ? '点击翻牌，随机选一家食堂' : '已翻到 ${_shown!.name}，点击再翻一张',
          child: GestureDetector(
            onTap: _handleTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              height: 318,
              transform: perspective,
              transformAlignment: Alignment.center,
              child: showBack
                  ? Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()..rotateY(math.pi),
                      child: _FlipBack(
                        item: _shown!,
                        onOpen: () => widget.onOpen(_shown!),
                      ),
                    )
                  : _FlipFront(count: widget.items.length),
            ),
          ),
        ),
        if (_shown != null) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.touch_app_rounded, size: 15, color: palette.hint),
              const SizedBox(width: 5),
              Text(
                '再点一次卡片，翻下一家',
                style: TextStyle(fontSize: 12.5, color: palette.hint),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _FlipFront extends StatelessWidget {
  const _FlipFront({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = canteenAccentOf(palette);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            canteenAccentOf(palette)
                .withValues(alpha: palette.isDark ? 0.34 : 0.92),
            Color.lerp(
              accent,
              palette.isDark ? Colors.black : Colors.white,
              0.24,
            )!,
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.22),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -22,
            top: -22,
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.08),
              ),
            ),
          ),
          Positioned(
            left: -30,
            bottom: -36,
            child: Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.07),
              ),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 66,
                    height: 66,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.ramen_dining_rounded,
                      size: 36,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    '今天吃什么？',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    count > 0 ? '点击翻牌，从 $count 家食堂里随机选一家' : '点击翻牌，随机选一家食堂',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: Colors.white.withValues(alpha: 0.9),
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.casino_rounded,
                          size: 16,
                          color: Colors.white,
                        ),
                        SizedBox(width: 6),
                        Text(
                          '点击翻牌',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FlipBack extends StatelessWidget {
  const _FlipBack({required this.item, required this.onOpen});

  final CanteenItem item;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = canteenAccentOf(palette);
    final cover = item.coverPhoto;
    return Container(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: palette.divider),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: palette.isDark ? 0.35 : 0.1),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (cover != null)
                  CanteenImage(path: cover, fallbackIconSize: 36)
                else
                  CanteenImageFallback(iconSize: 36),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Colors.black54],
                      stops: [0.45, 1],
                    ),
                  ),
                ),
                Positioned(
                  left: 12,
                  top: 12,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: Text(
                        '今日翻牌',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CanteenLocationPill(item.locationLabel),
                      const SizedBox(height: 6),
                      Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CanteenStars(average: item.rating.average, size: 16),
                    const SizedBox(width: 6),
                    Text(
                      item.rating.count > 0
                          ? '${item.rating.average.toStringAsFixed(1)} · ${item.rating.count} 人评分'
                          : '暂无评分',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: palette.labelText,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  item.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: palette.labelText,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(
                      '${item.comments.length} 条评论',
                      style: TextStyle(fontSize: 12, color: palette.hint),
                    ),
                    const Spacer(),
                    FilledButton.tonalIcon(
                      onPressed: onOpen,
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 0,
                        ),
                        foregroundColor: accent,
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      icon: const Icon(Icons.storefront_rounded, size: 16),
                      label: const Text('查看详情'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
