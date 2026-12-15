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

/// 工具箱：全部工具的宫格目录与课表、考试等查询卡片。
class ToolboxPage extends StatelessWidget {
  const ToolboxPage({super.key, this.registry});

  /// 可覆盖注册表；未指定时使用应用的全量注册信息。
  final AppRegistry? registry;

  static Future<void> _refreshAll(AppRegistry apps) => SilentRefresh.runAll(
    'shell.toolbox',
    {for (final app in apps.apps) app.id: ?app.onHomeRefresh},
  );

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
    final tools = apps.homeGridApps;
    final homeCards = [
      for (final app in apps.apps)
        if (app.homeCard case final card?) (app: app, builder: card),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('工具箱')),
      body: tools.isEmpty && homeCards.isEmpty
          ? _EmptyToolbox(palette: palette)
          : PullToRefresh(
              onRefresh: () => _refreshAll(apps),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  16,
                  20,
                  16,
                  16 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  if (tools.isNotEmpty)
                    LayoutBuilder(
                      builder: (context, constraints) =>
                          _buildGrid(context, tools, constraints.maxWidth),
                    ),
                  if (homeCards.isNotEmpty) ...[
                    if (tools.isNotEmpty) const SizedBox(height: 16),
                    for (final (index, entry) in homeCards.indexed) ...[
                      if (index > 0) const SizedBox(height: 12),
                      // 卡片空闲后逐张构建，优先读本地缓存。
                      DeferredWhileHidden(
                        key: ValueKey('home-${entry.app.id}'),
                        delay: Duration(milliseconds: 600 + index * 200),
                        builder: entry.builder,
                      ),
                    ],
                  ],
                ],
              ),
            ),
    );
  }

  Widget _buildGrid(
    BuildContext context,
    List<AppManifest> tools,
    double maxWidth,
  ) {
    // 4 列为主；屏幕很窄或系统字号很大时自动减列，避免名称挤成一列字。
    final labelSize = MediaQuery.textScalerOf(context).scale(12);
    final minCell = math.max(AppGridItem.tileSize + 14, labelSize * 5.2);
    final columns = (maxWidth / minCell).floor().clamp(1, 4);
    final rowHeight =
        AppGridItem.tileSize + 8 + AppGridItem.labelHeight(context) + 2;
    final rowCount = (tools.length + columns - 1) ~/ columns;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var row = 0; row < rowCount; row++) ...[
          if (row > 0) const SizedBox(height: 10),
          SizedBox(
            height: rowHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var col = 0; col < columns; col++)
                  if (row * columns + col < tools.length)
                    Expanded(
                      child: AppGridItem(
                        key: Key(
                          'toolbox_item_${tools[row * columns + col].id}',
                        ),
                        app: tools[row * columns + col],
                        onTap: () =>
                            _openApp(context, tools[row * columns + col]),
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
  }
}

class _EmptyToolbox extends StatelessWidget {
  const _EmptyToolbox({required this.palette});

  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.widgets_outlined, size: 40, color: palette.hint),
          const SizedBox(height: 12),
          Text(
            '暂无可用工具',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: palette.titleText,
            ),
          ),
        ],
      ),
    );
  }
}
