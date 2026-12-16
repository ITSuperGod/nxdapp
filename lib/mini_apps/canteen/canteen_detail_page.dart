import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_snack_bar.dart';
import '../../core/colors.dart';
import 'canteen_api.dart';
import 'canteen_controller.dart';
import 'canteen_models.dart';
import 'canteen_widgets.dart';

/// 食堂详情页：照片图廊、介绍、下单二维码、匿名评分与评论。
class CanteenDetailPage extends StatefulWidget {
  const CanteenDetailPage({
    super.key,
    required this.controller,
    required this.itemId,
  });

  /// 共享的食堂控制器，评分与评论结果会同步回列表。
  final CanteenController controller;

  /// 食堂编号。
  final int itemId;

  @override
  State<CanteenDetailPage> createState() => _CanteenDetailPageState();
}

class _CanteenDetailPageState extends State<CanteenDetailPage> {
  final _comment = TextEditingController();
  final _commentFocus = FocusNode();

  @override
  void dispose() {
    _comment.dispose();
    _commentFocus.dispose();
    super.dispose();
  }

  void _showMessage(
    String message, {
    AppSnackBarTone tone = AppSnackBarTone.info,
  }) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(AppSnackBar(tone: tone, content: Text(message)));
  }

  Future<void> _rate(int id, int score) async {
    if (widget.controller.ratingBusy) return;
    try {
      await widget.controller.rate(id, score);
      if (!mounted) return;
      _showMessage('已评 $score 星', tone: AppSnackBarTone.success);
    } on CanteenException catch (error) {
      if (!mounted) return;
      _showMessage(error.message, tone: AppSnackBarTone.error);
    } catch (_) {
      if (!mounted) return;
      _showMessage('评分失败，请稍后重试', tone: AppSnackBarTone.error);
    }
  }

  Future<void> _sendComment(int id) async {
    final text = _comment.text.trim();
    if (text.isEmpty) {
      _showMessage('请先写点评论内容', tone: AppSnackBarTone.warning);
      return;
    }
    if (widget.controller.commentBusy) return;
    try {
      await widget.controller.addComment(id, text);
      if (!mounted) return;
      _comment.clear();
      _commentFocus.unfocus();
      _showMessage('评论已发布', tone: AppSnackBarTone.success);
    } on CanteenException catch (error) {
      if (!mounted) return;
      _showMessage(error.message, tone: AppSnackBarTone.error);
    } catch (_) {
      if (!mounted) return;
      _showMessage('评论发布失败，请稍后重试', tone: AppSnackBarTone.error);
    }
  }

  void _openPhoto(String path) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black,
      builder: (_) => _CanteenPhotoViewer(path: path),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final item = controller.itemById(widget.itemId);
        if (item == null) {
          return Scaffold(
            backgroundColor: palette.pageBg,
            appBar: AppBar(title: const Text('食堂详情')),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.storefront_outlined,
                      size: 44,
                      color: palette.hint,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '这家食堂暂时不可见',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: palette.titleText,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '可能已被下架，或当前筛选列表已刷新。',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: palette.hint),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('返回列表'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        final meta = controller.meta;
        final maxComment = meta?.maxComment ?? 500;
        return Scaffold(
          backgroundColor: palette.pageBg,
          appBar: AppBar(
            title: Text(
              item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              _PhotoGallery(photos: item.photos, onOpen: _openPhoto),
              const SizedBox(height: 14),
              _HeaderCard(item: item),
              const SizedBox(height: 12),
              _DescriptionCard(description: item.description),
              if (item.qr case final qr?) ...[
                const SizedBox(height: 12),
                _QrCard(path: qr, onOpen: () => _openPhoto(qr)),
              ],
              const SizedBox(height: 12),
              _RatingCard(
                item: item,
                myRating: controller.ratingOf(item.id),
                busy: controller.ratingBusy,
                onRate: (score) => unawaited(_rate(item.id, score)),
              ),
              const SizedBox(height: 12),
              _CommentsCard(item: item),
            ],
          ),
          bottomNavigationBar: _CommentComposer(
            controller: _comment,
            focusNode: _commentFocus,
            maxLength: maxComment,
            busy: controller.commentBusy,
            onSend: () => unawaited(_sendComment(item.id)),
          ),
        );
      },
    );
  }
}

// ==================== 图廊与图片查看 ====================

class _PhotoGallery extends StatefulWidget {
  const _PhotoGallery({required this.photos, required this.onOpen});

  final List<String> photos;
  final ValueChanged<String> onOpen;

  @override
  State<_PhotoGallery> createState() => _PhotoGalleryState();
}

class _PhotoGalleryState extends State<_PhotoGallery> {
  int _index = 0;

  @override
  void didUpdateWidget(covariant _PhotoGallery oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_index >= widget.photos.length) _index = 0;
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final photos = widget.photos;
    if (photos.isEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(height: 190, child: CanteenImageFallback(iconSize: 44)),
      );
    }
    final current = _index.clamp(0, photos.length - 1);
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: AspectRatio(
            aspectRatio: 16 / 10,
            child: Stack(
              fit: StackFit.expand,
              children: [
                PageView.builder(
                  itemCount: photos.length,
                  onPageChanged: (value) => setState(() => _index = value),
                  itemBuilder: (context, index) => GestureDetector(
                    onTap: () => widget.onOpen(photos[index]),
                    child: CanteenImage(
                      path: photos[index],
                      semanticLabel: '食堂照片 ${index + 1}',
                    ),
                  ),
                ),
                Positioned(
                  right: 10,
                  top: 10,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      child: Text(
                        '${current + 1}/${photos.length}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (photos.length > 1) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var index = 0; index < photos.length; index++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: index == current ? 16 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: index == current
                        ? canteenAccentOf(palette)
                        : palette.divider,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _CanteenPhotoViewer extends StatelessWidget {
  const _CanteenPhotoViewer({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    final url = canteenAssetUrl(path);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('查看图片'),
      ),
      body: Center(
        child: InteractiveViewer(
          minScale: 1,
          maxScale: 4,
          child: url.isEmpty
              ? const Icon(
                  Icons.image_not_supported_outlined,
                  size: 48,
                  color: Colors.white54,
                )
              : Image.network(
                  url,
                  fit: BoxFit.contain,
                  loadingBuilder: (context, child, progress) {
                    if (progress == null) return child;
                    return const Center(
                      child: CircularProgressIndicator(color: Colors.white70),
                    );
                  },
                  errorBuilder: (context, error, stackTrace) => const Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.broken_image_outlined,
                        size: 48,
                        color: Colors.white54,
                      ),
                      SizedBox(height: 10),
                      Text('图片加载失败', style: TextStyle(color: Colors.white70)),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

// ==================== 信息卡片 ====================

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.item});

  final CanteenItem item;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final rating = item.rating;
    return CanteenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.name,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: palette.titleText,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Flexible(child: CanteenLocationPill(item.locationLabel)),
              if (item.createdAt > 0) ...[
                const SizedBox(width: 8),
                Text(
                  '分享于 ${canteenFormatRelativeTime(item.createdAt)}',
                  style: TextStyle(fontSize: 12, color: palette.hint),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              CanteenStars(average: rating.average, size: 18),
              const SizedBox(width: 8),
              Text(
                rating.count > 0
                    ? '${rating.average.toStringAsFixed(1)} 分 · ${rating.count} 人评分'
                    : '暂无评分',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: palette.labelText,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DescriptionCard extends StatelessWidget {
  const _DescriptionCard({required this.description});

  final String description;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return CanteenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const CanteenSectionTitle('食堂介绍'),
          const SizedBox(height: 8),
          Text(
            description,
            style: TextStyle(
              fontSize: 14.5,
              color: palette.labelText,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}

class _QrCard extends StatelessWidget {
  const _QrCard({required this.path, required this.onOpen});

  final String path;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = canteenAccentOf(palette);
    return CanteenCard(
      padding: const EdgeInsets.all(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onOpen,
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 78,
                height: 78,
                child: CanteenImage(path: path, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.qr_code_2_rounded, size: 18, color: accent),
                      const SizedBox(width: 4),
                      Text(
                        '下单二维码',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: palette.titleText,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '由分享同学提供，扫码前请核对是否为该食堂的官方渠道。点击可放大查看。',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: palette.hint,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: palette.chevron),
          ],
        ),
      ),
    );
  }
}

// ==================== 评分 ====================

class _RatingCard extends StatelessWidget {
  const _RatingCard({
    required this.item,
    required this.myRating,
    required this.busy,
    required this.onRate,
  });

  final CanteenItem item;
  final int? myRating;
  final bool busy;
  final ValueChanged<int> onRate;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = canteenAccentOf(palette);
    final rating = item.rating;
    return CanteenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CanteenSectionTitle(
            '匿名评分',
            trailing: rating.count > 0
                ? '${rating.average.toStringAsFixed(1)} 分 · ${rating.count} 人'
                : '还没有人评分',
          ),
          const SizedBox(height: 12),
          for (var score = 5; score >= 1; score--)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                children: [
                  SizedBox(
                    width: 32,
                    child: Text(
                      '$score 星',
                      style: TextStyle(fontSize: 12, color: palette.labelText),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: rating.ratioOf(score),
                        minHeight: 7,
                        backgroundColor: palette.rowDivider,
                        color: palette.warning,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 28,
                    child: Text(
                      '${rating.scoreCount(score)}',
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 12, color: palette.hint),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 6),
          Divider(height: 1, color: palette.rowDivider),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      myRating == null ? '我的评分' : '我的评分 · $myRating 星',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: palette.titleText,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      myRating == null ? '点击星星匿名评分' : '点击星星可以修改评分',
                      style: TextStyle(fontSize: 12, color: palette.hint),
                    ),
                  ],
                ),
              ),
              if (busy)
                SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: accent,
                  ),
                )
              else
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var score = 1; score <= 5; score++)
                      Semantics(
                        button: true,
                        label: '评 $score 星',
                        child: InkResponse(
                          onTap: () => onRate(score),
                          radius: 18,
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: Icon(
                              myRating != null && score <= myRating!
                                  ? Icons.star_rounded
                                  : Icons.star_outline_rounded,
                              size: 27,
                              color: myRating != null && score <= myRating!
                                  ? palette.warning
                                  : palette.hint.withValues(alpha: 0.7),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '评分匿名，不会记录你的身份；本机只记住你评过的星数，方便之后修改。',
            style: TextStyle(fontSize: 12, color: palette.hint, height: 1.4),
          ),
        ],
      ),
    );
  }
}

// ==================== 评论 ====================

class _CommentsCard extends StatelessWidget {
  const _CommentsCard({required this.item});

  final CanteenItem item;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final comments = item.commentsNewestFirst;
    return CanteenCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CanteenSectionTitle('评论', trailing: '${comments.length} 条'),
          const SizedBox(height: 10),
          if (comments.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: Column(
                  children: [
                    Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 30,
                      color: palette.hint,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '还没有评论，来说两句吧',
                      style: TextStyle(fontSize: 13.5, color: palette.hint),
                    ),
                  ],
                ),
              ),
            )
          else
            for (var index = 0; index < comments.length; index++) ...[
              if (index > 0) Divider(height: 22, color: palette.rowDivider),
              _CommentRow(comment: comments[index]),
            ],
        ],
      ),
    );
  }
}

class _CommentRow extends StatelessWidget {
  const _CommentRow({required this.comment});

  final CanteenComment comment;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = canteenAccentOf(palette);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: canteenTintOf(palette),
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.person_outline_rounded, size: 18, color: accent),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    '匿名同学',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: palette.labelText,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    canteenFormatRelativeTime(comment.effectiveAt),
                    style: TextStyle(fontSize: 12, color: palette.hint),
                  ),
                  if (comment.edited) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: palette.rowDivider,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        '已编辑',
                        style: TextStyle(fontSize: 10.5, color: palette.hint),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Text(
                comment.text,
                style: TextStyle(
                  fontSize: 14,
                  color: palette.titleText,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CommentComposer extends StatelessWidget {
  const _CommentComposer({
    required this.controller,
    required this.focusNode,
    required this.maxLength,
    required this.busy,
    required this.onSend,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final int maxLength;
  final bool busy;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final accent = canteenAccentOf(palette);
    return Material(
      color: palette.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: palette.divider)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: controller,
                    focusNode: focusNode,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: maxLength,
                    textInputAction: TextInputAction.newline,
                    decoration: InputDecoration(
                      hintText: '写点评论，匿名发布…',
                      counterText: '',
                      filled: true,
                      fillColor: palette.pageBg,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: BorderSide(color: palette.divider),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(20),
                        borderSide: BorderSide(color: palette.divider),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton.filled(
                    tooltip: '发布评论',
                    onPressed: busy ? null : onSend,
                    style: IconButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: canteenOnAccentOf(context),
                    ),
                    icon: busy
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: canteenOnAccentOf(context),
                            ),
                          )
                        : const Icon(Icons.send_rounded, size: 20),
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
