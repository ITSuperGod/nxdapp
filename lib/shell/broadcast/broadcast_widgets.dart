import 'package:flutter/material.dart';

import '../../core/colors.dart';
import '../../core/ui/app_bottom_sheet.dart';
import 'broadcast_controller.dart';
import 'broadcast_music.dart';
import 'broadcast_script.dart';

/// 首页列表顶部的「今日播报 / 今日推荐音乐」入口。
class BroadcastEntryCard extends StatelessWidget {
  const BroadcastEntryCard({
    super.key,
    required this.onStart,
    this.phase,
    this.music,
    this.musicEnabled = false,
  });

  final VoidCallback onStart;
  final BroadcastPhase? phase;

  /// 「今日推荐音乐」的播放控制器；为 null 时不显示音乐行。
  final BroadcastMusicController? music;
  final bool musicEnabled;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final busy = phase == BroadcastPhase.preparing;
    final player = music;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Material(
        color: palette.surface,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            InkWell(
              key: const Key('home_broadcast'),
              onTap: busy ? null : onStart,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: palette.accent.withValues(alpha: 0.12),
                      ),
                      child: Icon(
                        Icons.campaign_outlined,
                        size: 21,
                        color: palette.accent,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '今日播报',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: palette.titleText,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '天气、课程与待办，点一下听',
                            style: TextStyle(fontSize: 12, color: palette.hint),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (busy)
                      const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      Icon(
                        Icons.play_circle_outline,
                        color: palette.accent,
                        size: 26,
                      ),
                  ],
                ),
              ),
            ),
            if (musicEnabled && player != null) ...[
              Divider(height: 1, color: palette.rowDivider),
              _MusicRow(music: player),
            ],
          ],
        ),
      ),
    );
  }
}

/// 首页卡片里的「今日推荐音乐」行：解析结果 + 播放 / 暂停。
class _MusicRow extends StatelessWidget {
  const _MusicRow({required this.music});

  final BroadcastMusicController music;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final phase = music.phase;
    final preparing = phase == BroadcastMusicPhase.preparing;
    final playing = phase == BroadcastMusicPhase.playing;
    final track = music.track;
    final title = track?.label ?? '今日推荐音乐';
    final subtitle = switch (phase) {
      BroadcastMusicPhase.preparing => '正在解析曲目…',
      BroadcastMusicPhase.playing => '正在播放',
      BroadcastMusicPhase.paused => '已暂停',
      BroadcastMusicPhase.idle =>
        music.message ?? '点一下播放 · ${music.todayQuery}',
    };
    return InkWell(
      key: const Key('home_broadcast_music'),
      onTap: preparing ? null : music.toggle,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: palette.accent.withValues(alpha: 0.12),
              ),
              child: Icon(
                Icons.music_note_outlined,
                size: 21,
                color: palette.accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: palette.titleText,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: palette.hint),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (preparing)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              Icon(
                playing
                    ? Icons.pause_circle_outline
                    : Icons.play_circle_outline,
                color: palette.accent,
                size: 26,
              ),
          ],
        ),
      ),
    );
  }
}

/// 播报时贴在首页底部的迷你条。
class BroadcastBar extends StatelessWidget {
  const BroadcastBar({
    super.key,
    required this.controller,
    required this.onShowScript,
  });

  final BroadcastController controller;
  final VoidCallback onShowScript;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final phase = controller.phase;
    if (phase == BroadcastPhase.idle) return const SizedBox.shrink();
    final preparing = phase == BroadcastPhase.preparing;
    final plan = controller.plan;
    final title = preparing
        ? '正在准备今日播报…'
        : (plan == null || plan.segments.isEmpty)
        ? '正在播报…'
        : plan.segments.map((segment) => segment.title).join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Material(
        key: const Key('home_broadcast_bar'),
        color: palette.surface,
        elevation: 6,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
          child: Row(
            children: [
              if (preparing)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(Icons.graphic_eq, size: 20, color: palette.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: palette.titleText),
                ),
              ),
              if (!preparing && plan != null)
                TextButton(
                  onPressed: onShowScript,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('文稿'),
                ),
              IconButton(
                key: const Key('home_broadcast_stop'),
                tooltip: '停止播报',
                onPressed: controller.stop,
                icon: Icon(Icons.stop_rounded, color: palette.danger),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 播放「今日推荐音乐」时贴在首页底部的迷你条。
class BroadcastMusicBar extends StatelessWidget {
  const BroadcastMusicBar({super.key, required this.controller});

  final BroadcastMusicController controller;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final phase = controller.phase;
    if (phase == BroadcastMusicPhase.idle) return const SizedBox.shrink();
    final playing = phase == BroadcastMusicPhase.playing;
    final track = controller.track;
    final title = switch (phase) {
      BroadcastMusicPhase.preparing => '正在解析曲目…',
      _ => track?.label ?? '今日推荐音乐',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Material(
        key: const Key('home_music_bar'),
        color: palette.surface,
        elevation: 6,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
              child: Row(
                children: [
                  Icon(Icons.music_note, size: 20, color: palette.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: palette.titleText),
                    ),
                  ),
                  IconButton(
                    key: const Key('home_music_toggle'),
                    tooltip: playing ? '暂停' : '播放',
                    onPressed: phase == BroadcastMusicPhase.preparing
                        ? null
                        : controller.toggle,
                    icon: Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: palette.accent,
                    ),
                  ),
                  IconButton(
                    key: const Key('home_music_next'),
                    tooltip: '下一首',
                    onPressed: phase == BroadcastMusicPhase.preparing
                        ? null
                        : controller.next,
                    icon: const Icon(Icons.skip_next_rounded),
                  ),
                  IconButton(
                    key: const Key('home_music_stop'),
                    tooltip: '停止播放',
                    onPressed: controller.stop,
                    icon: Icon(Icons.stop_rounded, color: palette.danger),
                  ),
                ],
              ),
            ),
            StreamBuilder<Duration>(
              stream: controller.positionStream,
              builder: (context, snapshot) {
                final total = controller.duration?.inMilliseconds ?? 0;
                final position = snapshot.data?.inMilliseconds ?? 0;
                final value = total > 0
                    ? (position / total).clamp(0.0, 1.0)
                    : 0.0;
                return LinearProgressIndicator(
                  value: value,
                  minHeight: 2,
                  backgroundColor: palette.rowDivider,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// 显示当前播报文稿的底部弹层。
Future<void> showBroadcastScriptSheet(
  BuildContext context,
  BroadcastController controller,
) => showAppModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _ScriptSheet(controller: controller),
);

class _ScriptSheet extends StatelessWidget {
  const _ScriptSheet({required this.controller});

  final BroadcastController controller;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final plan = controller.plan;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '今日播报文稿',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: palette.titleText,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '文稿只在本机拼装，不会上传课程、考试或待办内容。',
                  style: TextStyle(fontSize: 12, color: palette.hint),
                ),
                const SizedBox(height: 14),
                if (plan == null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      '还没有生成文稿。',
                      style: TextStyle(fontSize: 14, color: palette.labelText),
                    ),
                  )
                else
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            plan.greeting,
                            style: TextStyle(
                              fontSize: 14,
                              color: palette.labelText,
                            ),
                          ),
                          for (final segment in plan.segments) ...[
                            const SizedBox(height: 10),
                            _ScriptSegment(segment: segment),
                          ],
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (controller.phase != BroadcastPhase.idle)
                      TextButton(
                        onPressed: controller.stop,
                        child: const Text('停止播报'),
                      ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('关闭'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ScriptSegment extends StatelessWidget {
  const _ScriptSegment({required this.segment});

  final BroadcastSegment segment;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: palette.pageBg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            segment.title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: palette.accent,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            segment.text,
            style: TextStyle(
              fontSize: 14,
              height: 1.5,
              color: palette.titleText,
            ),
          ),
        ],
      ),
    );
  }
}
