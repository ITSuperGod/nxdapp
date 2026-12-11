import 'package:flutter/material.dart';

import '../../core/app_registry.dart';
import '../../core/colors.dart';
import '../../core/pull_to_refresh.dart';
import '../../core/refresh/silent_refresh.dart';
import '../../mini_apps/registry.dart';
import '../deferred_while_hidden.dart';

/// 学习页：学业概览、成绩、学分与个人信息等学习卡片。
///
/// 卡片由各小程序通过 [AppManifest.studyCard] 提供，按登记的 order 排列；
/// 下拉只刷新这些卡片，不进入全屏入口。
class StudyPage extends StatelessWidget {
  const StudyPage({super.key, this.registry});

  /// 可覆盖注册表；未指定时使用应用的全量注册信息。
  final AppRegistry? registry;

  static Future<void> _refreshAll(AppRegistry apps) => SilentRefresh.runAll(
    'shell.study',
    {for (final app in apps.studyApps) app.id: ?app.studyCard?.onRefresh},
  );

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final apps = registry ?? appRegistry;
    final cards = apps.studyApps;
    return Scaffold(
      appBar: AppBar(title: const Text('学习')),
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
            if (cards.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Column(
                  children: [
                    Icon(Icons.school_outlined, size: 40, color: palette.hint),
                    const SizedBox(height: 8),
                    Text(
                      '绑定统一门户后可查看学业信息',
                      style: TextStyle(fontSize: 13, color: palette.hint),
                    ),
                  ],
                ),
              )
            else
              for (final (index, app) in cards.indexed) ...[
                if (index > 0) const SizedBox(height: 12),
                // 页签在后台预加载：卡片空闲时逐张构建并仅读本地缓存。
                DeferredWhileHidden(
                  key: ValueKey(app.id),
                  delay: Duration(milliseconds: 200 + index * 150),
                  builder: app.studyCard!.builder,
                ),
              ],
          ],
        ),
      ),
    );
  }
}
