/// 外部小程序把只读任务同步为日历待办的跨模块接口。
///
/// 日程页拥有待办存储；学习通等小程序不能直接 import 日程模块，只能通过这里
/// 登记的 [CalendarExternalTodos.sink] 提交按来源分组的待办快照。壳在启动时把
/// 日历控制器的实现登记进来；未登记（如 widget 测试）时调用方应按「没有日历」
/// 静默跳过。
///
/// 外部待办的详情由来源小程序自己展示：来源可登记 [CalendarExternalTodos.openers]，
/// 日程页只把用户点击的待办描述交给登记的回调，不依赖来源的内部实现。
library;

import 'package:flutter/widgets.dart';

/// 外部来源提交的一条待办。
@immutable
class CalendarExternalTodo {
  const CalendarExternalTodo({
    required this.externalId,
    required this.title,
    required this.dueDate,
    this.note = '',
    this.payload = const <String, Object?>{},
  });

  /// 来源内的稳定标识，用于重复同步时更新同一条待办。
  final String externalId;

  /// 待办标题。
  final String title;

  /// 到期自然日（当地零点；只取年月日）。
  final DateTime dueDate;

  /// 附加说明，例如来源、课程与具体截止时刻。
  final String note;

  /// 来源自己的可序列化快照（例如作业详情），日程模块只负责原样保存。
  final Map<String, Object?> payload;
}

/// 用一个完整快照替换某个来源在日历中的所有待办。
///
/// [source] 是来源标识，例如 `chaoxing`；[items] 为空表示该来源当前没有待办。
/// 同来源中不在 [items] 里的旧待办应被移除，其他来源与手动待办保持不变。
typedef CalendarExternalTodoSink = Future<void> Function(
  String source,
  List<CalendarExternalTodo> items,
);

/// 用户点击外部待办时交给来源小程序的描述。
@immutable
class CalendarExternalTodoAction {
  const CalendarExternalTodoAction({
    required this.source,
    required this.externalId,
    required this.title,
    this.note = '',
    this.payload = const <String, Object?>{},
  });

  /// 来源标识，例如 `chaoxing`。
  final String source;

  /// 来源内的稳定标识。
  final String externalId;

  /// 待办标题。
  final String title;

  /// 附加说明。
  final String note;

  /// 同步时保存的来源快照。
  final Map<String, Object?> payload;
}

/// 来源登记的打开回调：按 [CalendarExternalTodoAction] 打开对应详情。
typedef CalendarExternalTodoOpener = Future<void> Function(
  BuildContext context,
  CalendarExternalTodoAction action,
);

/// 全局登记点，由壳在启动时绑定日历控制器与外部来源打开回调。
abstract final class CalendarExternalTodos {
  static CalendarExternalTodoSink? sink;

  /// 按来源标识登记的打开回调；日程页只调用这里，不 import 来源小程序。
  static final Map<String, CalendarExternalTodoOpener> openers =
      <String, CalendarExternalTodoOpener>{};

  /// 该来源是否提供打开详情的能力。
  static bool canOpen(String source) => openers.containsKey(source.trim());

  /// 打开外部待办详情；来源未登记时静默返回 `false`。
  static Future<bool> open(
    BuildContext context,
    CalendarExternalTodoAction action,
  ) async {
    final opener = openers[action.source.trim()];
    if (opener == null) return false;
    await opener(context, action);
    return true;
  }
}
