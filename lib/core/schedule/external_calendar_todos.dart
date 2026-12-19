/// 外部小程序把只读任务同步为日历待办的跨模块接口。
///
/// 日程页拥有待办存储；学习通等小程序不能直接 import 日程模块，只能通过这里
/// 登记的 [CalendarExternalTodos.sink] 提交按来源分组的待办快照。壳在启动时把
/// 日历控制器的实现登记进来；未登记（如 widget 测试）时调用方应按「没有日历」
/// 静默跳过。
library;

import 'package:flutter/foundation.dart';

/// 外部来源提交的一条待办。
@immutable
class CalendarExternalTodo {
  const CalendarExternalTodo({
    required this.externalId,
    required this.title,
    required this.dueDate,
    this.note = '',
  });

  /// 来源内的稳定标识，用于重复同步时更新同一条待办。
  final String externalId;

  /// 待办标题。
  final String title;

  /// 到期自然日（当地零点；只取年月日）。
  final DateTime dueDate;

  /// 附加说明，例如来源、课程与具体截止时刻。
  final String note;
}

/// 用一个完整快照替换某个来源在日历中的所有待办。
///
/// [source] 是来源标识，例如 `chaoxing`；[items] 为空表示该来源当前没有待办。
/// 同来源中不在 [items] 里的旧待办应被移除，其他来源与手动待办保持不变。
typedef CalendarExternalTodoSink = Future<void> Function(
  String source,
  List<CalendarExternalTodo> items,
);

/// 全局登记点，由壳在启动时绑定日历控制器。
abstract final class CalendarExternalTodos {
  static CalendarExternalTodoSink? sink;
}
