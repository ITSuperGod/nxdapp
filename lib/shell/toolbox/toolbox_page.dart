import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_manifest.dart';
import '../../core/app_registry.dart';
import '../../core/colors.dart';
import '../../core/navigation/app_navigation.dart';
import '../../core/pull_to_refresh.dart';
import '../../core/refresh/silent_refresh.dart';
import '../../core/ui/miuix_dialog.dart';
import '../../mini_apps/registry.dart';
import '../deferred_while_hidden.dart';
import '../home/app_grid_item.dart';

/// 工具箱：全部小程序宫格 + 原学习页卡片。
///
/// 首页改为日程后，查询类入口都收在这里；下拉同时刷新这些模块的卡片。
class ToolboxPage extends StatelessWidget {
  const ToolboxPage({super.key, this.registry});

  /// 可覆盖注册表；未指定时使用应用的全量注册信息。
  final AppRegistry? registry;

  static Future<void> _refreshAll(AppRegistry apps) =>
      SilentRefresh.runAll('shell.toolbox', {
        for (final app in apps.apps)
          if ((app.onHomeRefresh ?? app.studyCard?.onRefresh) case final task?)
            app.id: task,
      });

  Future<void> _openApp(BuildContext context, AppManifest app) async {
    if (app.entryNotice case final notice?) {
      final proceed = await showMiuixConfirmDialog(
        context,
        title: notice.title,
        message: notice.message,
        confirmLabel: '继续',
        useRootNavigator: true,
      );
      if (!proceed || !context.mounted) return;
    }
    AppNavigation.push(context, '/apps/${app.id}');
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final apps = registry ?? appRegistry;
    final gridApps = apps.homeGridApps;
    final homeCards = [
      for (final app in apps.apps)
        if (app.homeCard case final card?) (app: app, builder: card),
    ];
    final cards = apps.studyApps;
    return Scaffold(
      appBar: AppBar(title: const Text('工具箱')),
      body: PullToRefresh(
        onRefresh: () => _refreshAll(apps),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            16 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            for (final (index, entry) in homeCards.indexed) ...[
              if (index > 0) const SizedBox(height: 12),
              // 与首页一致：卡片空闲后逐张构建，优先读本地缓存。
              DeferredWhileHidden(
                key: ValueKey('home-${entry.app.id}'),
                delay: Duration(milliseconds: 600 + index * 200),
                builder: entry.builder,
              ),
            ],
            if (homeCards.isNotEmpty) const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.symmetric(
                vertical: 16,
                horizontal: 12,
              ),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final labelSize = MediaQuery.textScalerOf(context).scale(12);
                  final columns =
                      (constraints.maxWidth / math.max(46, labelSize * 3))
                          .floor()
                          .clamp(1, 4);
                  final rowHeight = 46 + 7 + labelSize * 2.5 + 8;
                  final rowCount = (gridApps.length + columns - 1) ~/ columns;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var row = 0; row < rowCount; row++) ...[
                        if (row > 0) const SizedBox(height: 14),
                        SizedBox(
                          height: rowHeight,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var col = 0; col < columns; col++)
                                if (row * columns + col < gridApps.length)
                                  Expanded(
                                    child: AppGridItem(
                                      app: gridApps[row * columns + col],
                                      onTap: () => _openApp(
                                        context,
                                        gridApps[row * columns + col],
                                      ),
                                    ),
                                  )
                                else
                                  const Spacer(),
                            ],
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
            if (cards.isNotEmpty) ...[
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 6),
                child: Text(
                  '常用',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: palette.labelText,
                  ),
                ),
              ),
              for (final (index, app) in cards.indexed) ...[
                if (index > 0) const SizedBox(height: 12),
                // 页签在后台预加载：卡片空闲时逐张构建并仅读本地缓存。
                DeferredWhileHidden(
                  key: ValueKey(app.id),
                  delay: Duration(milliseconds: 2000 + index * 200),
                  builder: app.studyCard!.builder,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
