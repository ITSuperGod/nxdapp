import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/colors.dart';
import 'aolan_controller.dart';
import 'aolan_widgets.dart';

/// 学生证 / 基本信息（只读）。
class AolanStudentCardView extends StatelessWidget {
  const AolanStudentCardView({super.key, required this.controller});

  final AolanController controller;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final c = controller;
    final card = c.studentCard;
    if (card == null) {
      if (c.studentCardLoading) {
        return const AolanLoadingView(label: '正在加载学生证信息…');
      }
      if (c.studentCardError != null) {
        return AolanStateView(
          icon: Icons.cloud_off_rounded,
          title: '学生证信息加载失败',
          message: c.studentCardError,
          actionLabel: '重试',
          onAction: () => unawaited(c.loadStudentCard(force: true)),
        );
      }
      return const AolanLoadingView(label: '正在加载学生证信息…');
    }
    return RefreshIndicator(
      color: palette.accent,
      onRefresh: () => c.loadStudentCard(force: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
        children: [
          if (c.studentCardLoading) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                minHeight: 3,
                color: palette.accent,
                backgroundColor: palette.divider,
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (c.studentCardError != null) ...[
            AolanInlineError(
              message: c.studentCardError!,
              onRetry: () => unawaited(c.loadStudentCard(force: true)),
            ),
            const SizedBox(height: 10),
          ],
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: palette.divider),
            ),
            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  color: palette.accent.withValues(alpha: 0.1),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _StudentPhoto(controller: c),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _display(card.name),
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                height: 1.3,
                                color: palette.titleText,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _HeaderLine(
                              label: '学院',
                              value: _display(card.college),
                            ),
                            const SizedBox(height: 4),
                            _HeaderLine(
                              label: '班级',
                              value: _display(card.className),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                  child: Column(
                    children: [
                      _InfoRow(label: '学号', value: _display(card.studentId)),
                      Divider(height: 1, color: palette.rowDivider),
                      _InfoRow(label: '姓名', value: _display(card.name)),
                      Divider(height: 1, color: palette.rowDivider),
                      _InfoRow(label: '学院', value: _display(card.college)),
                      Divider(height: 1, color: palette.rowDivider),
                      _InfoRow(label: '班级', value: _display(card.className)),
                      Divider(height: 1, color: palette.rowDivider),
                      _InfoRow(label: '宿舍', value: _display(card.dorm)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '信息来自奥蓝手机版学生证页面，仅在本机展示；不会写入日志或上传到其他服务。',
              style: TextStyle(fontSize: 12, height: 1.5, color: palette.hint),
            ),
          ),
        ],
      ),
    );
  }

  static String _display(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? '—' : trimmed;
  }
}

class _StudentPhoto extends StatelessWidget {
  const _StudentPhoto({required this.controller});

  final AolanController controller;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      width: 82,
      height: 108,
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: _buildChild(palette),
    );
  }

  Widget _buildChild(AppPalette palette) {
    final bytes = controller.studentPhotoBytes;
    if (bytes != null) return _PhotoImage(bytes: bytes);
    if (controller.studentPhotoLoading) {
      return const Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      );
    }
    return Center(
      child: Icon(Icons.person_outline_rounded, size: 40, color: palette.hint),
    );
  }
}

class _PhotoImage extends StatelessWidget {
  const _PhotoImage({required this.bytes});

  final Uint8List bytes;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Image.memory(
      bytes,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      cacheWidth: 246,
      errorBuilder: (_, _, _) => Center(
        child: Icon(
          Icons.person_outline_rounded,
          size: 40,
          color: palette.hint,
        ),
      ),
    );
  }
}

class _HeaderLine extends StatelessWidget {
  const _HeaderLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Text(
      '$label：$value',
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 13, height: 1.4, color: palette.labelText),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 62,
            child: Text(
              label,
              style: TextStyle(fontSize: 13.5, color: palette.labelText),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                fontWeight: FontWeight.w500,
                color: palette.titleText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
