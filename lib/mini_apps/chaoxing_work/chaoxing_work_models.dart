import 'package:flutter/foundation.dart';

/// 学习通作业/测试的完成状态判定。
bool isChaoxingCompletedStatus(String status) =>
    RegExp(r'已完成|已提交|已批阅|已批复|已通过|已评分|已打分|已交|待批阅|待评分').hasMatch(status);

/// 学习通作业列表中的相对截止文案是否表示已经截止。
bool isChaoxingClosedText(String text) =>
    RegExp(r'已截止|已过期|已结束|逾期|已关闭').hasMatch(text);

/// 学习通作业详情页解析出的原生字段。
@immutable
class ChaoxingWorkDetail {
  const ChaoxingWorkDetail({
    required this.title,
    required this.course,
    required this.status,
    this.startsAt,
    this.dueAt,
    this.yearInferred = false,
    this.summary = '',
    this.fullScore,
  });

  /// 作业标题；解析失败时保留列表标题。
  final String title;

  /// 课程名称；解析失败时保留列表课程。
  final String course;

  /// 作业状态；未解析到时为空字符串。
  final String status;

  /// 作答开始时间（UTC）；页面未给出时为 `null`。
  final DateTime? startsAt;

  /// 作答截止时间（UTC）；页面未给出时为 `null`。
  final DateTime? dueAt;

  /// [dueAt]/[startsAt] 是否省略了年份并按最近日期推断。
  final bool yearInferred;

  /// 作业要求/说明正文（最多约 800 字）；未解析到时为空字符串。
  final String summary;

  /// 满分；未解析到时为 `null`。
  final double? fullScore;

  ChaoxingWorkDetail copyWith({
    String? title,
    String? course,
    String? status,
    DateTime? startsAt,
    DateTime? dueAt,
    bool? yearInferred,
    String? summary,
    double? fullScore,
  }) {
    return ChaoxingWorkDetail(
      title: title ?? this.title,
      course: course ?? this.course,
      status: status ?? this.status,
      startsAt: startsAt ?? this.startsAt,
      dueAt: dueAt ?? this.dueAt,
      yearInferred: yearInferred ?? this.yearInferred,
      summary: summary ?? this.summary,
      fullScore: fullScore ?? this.fullScore,
    );
  }
}

/// 一条学习通作业记录。
@immutable
class ChaoxingWorkItem {
  const ChaoxingWorkItem({
    required this.id,
    required this.title,
    required this.course,
    required this.status,
    required this.completed,
    required this.detailUrl,
    this.startsAt,
    this.dueAt,
    this.remaining,
    this.fetchedAt,
    this.closed = false,
    this.detail,
    this.detailError,
  });

  /// 去重用的稳定标识（基于课程与作业 ID）。
  final String id;

  /// 列表页标题。
  final String title;

  /// 列表页课程名。
  final String course;

  /// 列表页状态。
  final String status;

  /// 列表页状态是否已提交/完成。
  final bool completed;

  /// 列表中的详情地址；不可用时为 `null`。
  final Uri? detailUrl;

  /// 详情页解析出的开始时间（UTC）。
  final DateTime? startsAt;

  /// 详情页解析出的截止时间（UTC）。
  final DateTime? dueAt;

  /// 列表页相对剩余时间（抓取时刻的剩余量）。
  final Duration? remaining;

  /// 列表页抓取时刻（UTC）。
  final DateTime? fetchedAt;

  /// 列表页是否明确标记已截止/已结束。
  final bool closed;

  /// 已解析的详情；未抓取成功时为 `null`。
  final ChaoxingWorkDetail? detail;

  /// 详情抓取或解析失败时的简短说明。
  final String? detailError;

  bool get isCompleted =>
      completed ||
      (detail != null && isChaoxingCompletedStatus(detail!.status));

  String get displayTitle {
    final value = detail?.title.trim() ?? '';
    return value.isNotEmpty ? value : title;
  }

  String get displayCourse {
    final value = detail?.course.trim() ?? '';
    return value.isNotEmpty ? value : course;
  }

  String get displayStatus {
    final value = detail?.status.trim() ?? '';
    if (value.isNotEmpty) return value;
    return status.trim().isEmpty ? '未完成' : status.trim();
  }

  DateTime? get estimatedDueAt {
    final anchor = fetchedAt;
    final left = remaining;
    if (anchor == null || left == null) return null;
    return anchor.add(left);
  }

  DateTime? get displayDueAt => detail?.dueAt ?? dueAt ?? estimatedDueAt;

  DateTime? get displayStartsAt => detail?.startsAt ?? startsAt;

  bool get hasAbsoluteDeadline => detail?.dueAt != null || dueAt != null;

  String get summary => detail?.summary ?? '';

  double? get fullScore => detail?.fullScore;

  bool isOverdueAt(DateTime nowUtc) {
    if (closed) return true;
    final due = displayDueAt;
    return due != null && !due.isAfter(nowUtc);
  }

  ChaoxingWorkItem withDetail(ChaoxingWorkDetail value) {
    return ChaoxingWorkItem(
      id: id,
      title: title,
      course: course,
      status: status,
      completed: completed,
      detailUrl: detailUrl,
      startsAt: startsAt,
      dueAt: dueAt,
      remaining: remaining,
      fetchedAt: fetchedAt,
      closed: closed,
      detail: value,
      detailError: null,
    );
  }

  ChaoxingWorkItem withDetailError(String message) {
    return ChaoxingWorkItem(
      id: id,
      title: title,
      course: course,
      status: status,
      completed: completed,
      detailUrl: detailUrl,
      startsAt: startsAt,
      dueAt: dueAt,
      remaining: remaining,
      fetchedAt: fetchedAt,
      closed: closed,
      detail: detail,
      detailError: message,
    );
  }
}

/// 一次作业列表页解析结果。
@immutable
class ChaoxingWorkListResult {
  const ChaoxingWorkListResult({required this.recognized, required this.items});

  /// 页面结构是否可识别（避免把改版/错误页误当成“没有作业”）。
  final bool recognized;

  /// 列表页解析出的全部记录（含已完成）。[items] 中已完成项由调用方过滤。
  final List<ChaoxingWorkItem> items;
}
