import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_snack_bar.dart';
import '../../core/colors.dart';
import 'aolan_api.dart';
import 'aolan_controller.dart';
import 'aolan_models.dart';
import 'aolan_widgets.dart';

/// 公告正文详情页（只读）。
class AolanAnnouncementDetailPage extends StatefulWidget {
  const AolanAnnouncementDetailPage({
    super.key,
    required this.controller,
    required this.item,
  });

  final AolanController controller;
  final AolanAnnouncementItem item;

  @override
  State<AolanAnnouncementDetailPage> createState() =>
      _AolanAnnouncementDetailPageState();
}

class _AolanAnnouncementDetailPageState
    extends State<AolanAnnouncementDetailPage> {
  late Future<AolanAnnouncementDetail> _future;
  String? _openingName;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _openAttachment(AolanAttachment attachment) async {
    if (_openingName != null) return;
    final messenger = ScaffoldMessenger.of(context);
    void showHint(String message) {
      if (!mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(AppSnackBar(content: Text(message)));
    }

    if (attachment.isArchive) {
      showHint('压缩包暂不支持在线打开');
      return;
    }
    if (!attachment.canDownload) {
      showHint('该附件暂不支持下载');
      return;
    }
    setState(() => _openingName = attachment.name);
    try {
      final file = await widget.controller.downloadAttachment(attachment);
      if (!mounted) return;
      await widget.controller.openDownloadedAttachment(file);
    } on AolanException catch (error) {
      showHint(error.message);
    } catch (_) {
      showHint('附件打开失败，请稍后重试');
    } finally {
      if (mounted) setState(() => _openingName = null);
    }
  }

  void _load() {
    final url = widget.item.detailUrl;
    if (url == null || url.isEmpty) {
      _future = Future.value(
        AolanAnnouncementDetail(
          title: widget.item.title,
          publishTime: widget.item.date,
          body: '',
          attachments: const [],
        ),
      );
      return;
    }
    _future = widget.controller.fetchAnnouncementDetail(url);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      backgroundColor: palette.pageBg,
      appBar: AppBar(title: const Text('公告详情')),
      body: FutureBuilder<AolanAnnouncementDetail>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const AolanLoadingView(label: '正在加载公告正文…');
          }
          if (snapshot.hasError) {
            final error = snapshot.error;
            final message = error is AolanException
                ? error.message
                : '公告详情加载失败，请稍后重试';
            return AolanStateView(
              icon: Icons.cloud_off_rounded,
              title: '正文加载失败',
              message: message,
              actionLabel: '重试',
              onAction: () => setState(_load),
            );
          }
          final detail = snapshot.data!;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: palette.divider),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      detail.title,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        height: 1.4,
                        color: palette.titleText,
                      ),
                    ),
                    if (detail.publishTime.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        detail.publishTime,
                        style: TextStyle(fontSize: 12.5, color: palette.hint),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Divider(height: 1, color: palette.rowDivider),
                    const SizedBox(height: 14),
                    if (detail.body.isEmpty)
                      Text(
                        '该公告没有可展示的正文内容。',
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.6,
                          color: palette.labelText,
                        ),
                      )
                    else
                      SelectableText(
                        detail.body,
                        style: TextStyle(
                          fontSize: 14.5,
                          height: 1.7,
                          color: palette.titleText,
                        ),
                      ),
                    if (detail.attachments.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      Text(
                        '附件（点击文档、视频等可用系统应用打开，压缩包暂不支持）',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: palette.labelText,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final attachment in detail.attachments)
                        _AttachmentTile(
                          attachment: attachment,
                          opening: _openingName == attachment.name,
                          enabled: _openingName == null,
                          onTap: () => unawaited(_openAttachment(attachment)),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({
    required this.attachment,
    required this.opening,
    required this.enabled,
    required this.onTap,
  });

  final AolanAttachment attachment;
  final bool opening;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final unsupported = attachment.isArchive || !attachment.canDownload;
    return InkWell(
      onTap: enabled && !unsupported ? onTap : null,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(
                unsupported
                    ? Icons.lock_outline_rounded
                    : Icons.attach_file_rounded,
                size: 17,
                color: unsupported ? palette.hint : palette.accent,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    attachment.name,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.4,
                      color: unsupported
                          ? palette.labelText
                          : palette.titleText,
                    ),
                  ),
                  if (attachment.isArchive)
                    Text(
                      '压缩包暂不支持在线打开',
                      style: TextStyle(fontSize: 11.5, color: palette.hint),
                    )
                  else if (!attachment.canDownload)
                    Text(
                      '暂不支持下载',
                      style: TextStyle(fontSize: 11.5, color: palette.hint),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: opening
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: palette.accent,
                      ),
                    )
                  : Icon(
                      unsupported
                          ? Icons.block_rounded
                          : Icons.open_in_new_rounded,
                      size: 15,
                      color: palette.hint,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
