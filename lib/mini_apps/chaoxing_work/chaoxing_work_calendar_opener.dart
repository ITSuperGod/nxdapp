import 'package:flutter/material.dart';

import '../../core/navigation/app_page.dart';
import '../../core/schedule/external_calendar_todos.dart';
import 'chaoxing_work_detail_page.dart';
import 'chaoxing_work_page.dart';
import 'chaoxing_work_parser.dart';

/// 从首页学习通作业待办打开详情：优先使用同步时保存的本地快照，快照缺失时
/// 进入学习通作业页按作业 ID 重新获取。
Future<void> openChaoxingWorkFromCalendar(
  BuildContext context,
  CalendarExternalTodoAction action,
) async {
  final item = restoreChaoxingWorkItem(action);
  if (item != null) {
    await Navigator.of(context).push<void>(
      AppPageRoute<void>(builder: (_) => ChaoxingWorkDetailPage(item: item)),
    );
    return;
  }
  await Navigator.of(context).push<void>(
    AppPageRoute<void>(
      builder: (_) => ChaoxingWorkPage(initialWorkId: action.externalId),
    ),
  );
}
