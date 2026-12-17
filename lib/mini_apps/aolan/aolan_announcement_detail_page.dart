import 'dart:async';

import 'package:flutter/material.dart';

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

  @override
  void initState() {
    super.initState();
    _load();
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
                        '附件（仅展示，本版本不提供下载）',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: palette.labelText,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final name in detail.attachments)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.attach_file_rounded,
                                size: 17,
                                color: palette.hint,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  name,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    height: 1.4,
                                    color: palette.titleText,
                                  ),
                                ),
                              ),
                            ],
                          ),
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
