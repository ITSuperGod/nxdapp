import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/colors.dart';
import 'canteen_models.dart';
import 'canteen_widgets.dart';

/// 「今天吃什么」3D 随机翻牌卡片。
///
/// 正面提示点击翻牌并显示今日剩余次数，点击后随机翻到一家食堂；再次点击会
/// 先翻回正面，再翻出下一家（尽量避开上一次结果）。额度用完后翻回正面显示
/// 用尽状态，不再抽取新食堂。系统关闭动画时直接切换结果。
class CanteenFlipCard extends StatefulWidget {
  const CanteenFlipCard({
    super.key,
    required this.items,
    required this.resetVersion,
    required this.remaining,
    required this.onPick,
    required this.onOpen,
  });

  /// 当前筛选与排序下的候选食堂。
  final List<CanteenItem> items;

  /// 筛选或排序变化时递增；变化后卡片翻回正面。
  final int resetVersion;

  /// 今日剩余翻牌次数。
  final int remaining;

  /// 随机抽取下一家；返回 `null` 表示当前没有可选食堂或今日次数已用完。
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
      // 今日次数已用完时正面不再响应点击，也不触发抽取。
      if (widget.remaining <= 0) return;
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
    // 额度已用完时只翻回正面展示用尽状态，不再抽取新食堂。
    if (widget.remaining <= 0) {
      if (reduceMotion) {
        setState(() {
          _shown = null;
          _flip.value = 0;
        });
        return;
      }
      setState(() => _busy = true);
      try {
        await _flip.reverse();
      } catch (_) {
        return;
      }
      if (!mounted) return;
      setState(() {
        _shown = null;
        _busy = false;
      });
      return;
    }
    if (reduceMotion) {
      final picked = widget.onPick();
      if (!mounted) return;
      if (picked == null) {
        setState(() {
          _shown = null;
          _flip.value = 0;
        });
        return;
      }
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
      setState(() {
        _shown = null;
        _busy = false;
      });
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
          label: _shown == null
              ? (widget.remaining > 0
                    ? '点击翻牌，随机选一家食堂，今日剩余 ${widget.remaining} 次'
                    : '今日翻牌次数已用完，明天再来')
              : widget.remaining > 0
              ? '已翻到 ${_shown!.name}，点击再翻一张'
              : '已翻到 ${_shown!.name}，今日翻牌次数已用完，点击翻回正面',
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
                  : _FlipFront(
                      count: widget.items.length,
                      remaining: widget.remaining,
                    ),
            ),
          ),
        ),
        if (_shown != null) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                widget.remaining > 0
                    ? Icons.touch_app_rounded
                    : Icons.schedule_rounded,
                size: 15,
                color: palette.hint,
              ),
              const SizedBox(width: 5),
              Text(
                widget.remaining > 0 ? '再点一次卡片，翻下一家' : '今日翻牌次数已用完，明天再来',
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
  const _FlipFront({required this.count, required this.remaining});

  final int count;
  final int remaining;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = canteenAccentOf(palette);
    final exhausted = remaining <= 0;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: palette.divider),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: exhausted ? palette.pageBg : canteenTintOf(palette),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(
                  Icons.ramen_dining_rounded,
                  size: 34,
                  color: exhausted ? palette.hint : accent,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                exhausted ? '今天的翻牌用完了' : '今天吃什么？',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: palette.titleText,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                exhausted
                    ? '每天最多翻 $kCanteenDailyFlipLimit 次，明天会自动恢复'
                    : count > 0
                    ? '点击翻牌，从 $count 家食堂里随机选一家'
                    : '点击翻牌，随机选一家食堂',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  color: exhausted ? palette.hint : palette.labelText,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: exhausted ? palette.pageBg : canteenTintOf(palette),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: exhausted ? palette.divider : Colors.transparent,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      exhausted ? Icons.schedule_rounded : Icons.casino_rounded,
                      size: 16,
                      color: exhausted ? palette.hint : accent,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      exhausted ? '明天再来' : '点击翻牌',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: exhausted ? palette.hint : accent,
                      ),
                    ),
                  ],
                ),
              ),
              if (!exhausted) ...[
                const SizedBox(height: 10),
                Text(
                  '今日剩余 $remaining 次',
                  style: TextStyle(fontSize: 12, color: palette.hint),
                ),
              ],
            ],
          ),
        ),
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
                        backgroundColor: canteenTintOf(palette),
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
