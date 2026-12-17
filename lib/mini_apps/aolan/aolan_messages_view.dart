import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/colors.dart';
import 'aolan_controller.dart';
import 'aolan_models.dart';
import 'aolan_widgets.dart';

/// 我的消息 / 审批进度：解析奥蓝首页的「我的消息」提醒。
class AolanMessagesView extends StatelessWidget {
  const AolanMessagesView({super.key, required this.controller});

  final AolanController controller;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final c = controller;
    if (c.messages.isEmpty) {
      if (c.messagesLoading) {
        return const AolanLoadingView(label: '正在加载消息…');
      }
      if (c.messagesError != null) {
        return AolanStateView(
          icon: Icons.cloud_off_rounded,
          title: '消息加载失败',
          message: c.messagesError,
          actionLabel: '重试',
          onAction: () => unawaited(c.loadMessages(force: true)),
        );
      }
      return RefreshIndicator(
        color: palette.accent,
        onRefresh: () => c.loadMessages(force: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 72),
            AolanStateView(
              icon: Icons.notifications_none_rounded,
              title: '暂无待办消息',
              message: '奥蓝首页目前没有消息或审批提醒；各申请的审批进度也可以在「申请」里逐项查看。',
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      color: palette.accent,
      onRefresh: () => c.loadMessages(force: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
            child: Text(
              '来自奥蓝首页的消息与审批提醒',
              style: TextStyle(fontSize: 12.5, color: palette.labelText),
            ),
          ),
          if (c.messagesLoading) ...[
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
          if (c.messagesError != null) ...[
            AolanInlineError(
              message: c.messagesError!,
              onRetry: () => unawaited(c.loadMessages(force: true)),
            ),
            const SizedBox(height: 10),
          ],
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: palette.divider),
            ),
            child: Column(
              children: [
                for (var i = 0; i < c.messages.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      indent: 14,
                      endIndent: 14,
                      color: palette.rowDivider,
                    ),
                  _MessageTile(message: c.messages[i]),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageTile extends StatelessWidget {
  const _MessageTile({required this.message});

  final AolanMessage message;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  message.title,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    height: 1.4,
                    color: palette.titleText,
                  ),
                ),
              ),
              if (message.time.isNotEmpty) ...[
                const SizedBox(width: 10),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    message.time,
                    style: TextStyle(fontSize: 12, color: palette.hint),
                  ),
                ),
              ],
            ],
          ),
          if (message.opinion.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: BoxDecoration(
                color: palette.pageBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '辅导员审批意见：${message.opinion}',
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.5,
                  color: palette.labelText,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
