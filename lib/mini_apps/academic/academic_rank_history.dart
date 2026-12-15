import 'academic_models.dart';

/// 排名快照最多保留的条数（按天去重后）。
const int maxAcademicRankSnapshots = 60;

/// 排名历史里同一学号最多保留的账号份数，避免切换账号后无限增长。
const int maxAcademicRankStudents = 5;

/// 学业概览成功获取时留下的一天一条排名快照。
///
/// 教务/信息门户没有排名历史接口，折线图完全由这些本地快照绘制。
class AcademicRankSnapshot {
  const AcademicRankSnapshot({
    required this.date,
    required this.majorRank,
    required this.classRank,
    required this.fetchedAt,
  });

  /// 日期键 `yyyy-MM-dd`（本地自然日，同日只保留最新一条）。
  final String date;

  /// 专业排名原文（`ZYPM`）。
  final String majorRank;

  /// 班级排名原文（`BJPM`）。
  final String classRank;

  /// 这条数据实际拉取的时间。
  final DateTime fetchedAt;

  /// 专业排名解析为正整数；空、非数字、`0` 等无效值返回 null。
  int? get majorRankValue => parseRankValue(majorRank);

  /// 班级排名解析为正整数；无效值返回 null。
  int? get classRankValue => parseRankValue(classRank);

  factory AcademicRankSnapshot.fromSummary(AcademicSummary summary) =>
      AcademicRankSnapshot(
        date: rankDateKey(summary.fetchedAt),
        majorRank: summary.majorRank,
        classRank: summary.classRank,
        fetchedAt: summary.fetchedAt,
      );

  factory AcademicRankSnapshot.fromJson(Map<String, dynamic> json) {
    final fetchedAt = DateTime.tryParse(json['fetchedAt']?.toString() ?? '');
    final date = (json['date'] ?? '').toString().trim();
    if (fetchedAt == null || date.isEmpty) {
      throw const FormatException('排名快照缺少日期或获取时间');
    }
    return AcademicRankSnapshot(
      date: date,
      majorRank: (json['majorRank'] ?? '').toString(),
      classRank: (json['classRank'] ?? '').toString(),
      fetchedAt: fetchedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'date': date,
    'majorRank': majorRank,
    'classRank': classRank,
    'fetchedAt': fetchedAt.toIso8601String(),
  };
}

/// 把时间格式化为本地自然日键 `yyyy-MM-dd`。
String rankDateKey(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${time.year.toString().padLeft(4, '0')}-${two(time.month)}-${two(time.day)}';
}

/// 把排名文本解析为正整数；支持 `12`、`12名`、`第12名`、`12/120` 这类
/// 只含单个名次数字的写法，其他（空串、`-`、`暂无`、`0`、`null`、小数、
/// 区间）一律返回 null。
int? parseRankValue(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final match = RegExp(r'^(?:第\s*)?(\d+)\s*名?(?:\s*/\s*\d+)?$')
      .firstMatch(text);
  if (match == null) return null;
  final value = int.tryParse(match.group(1)!);
  if (value == null || value <= 0) return null;
  return value;
}

/// 把一条新快照并入已有历史：同日覆盖为最新，按日期升序，最多保留 [limit] 条。
List<AcademicRankSnapshot> mergeRankSnapshot(
  List<AcademicRankSnapshot> existing,
  AcademicRankSnapshot next, {
  int limit = maxAcademicRankSnapshots,
}) {
  final byDate = <String, AcademicRankSnapshot>{};
  for (final item in existing) {
    byDate[item.date] = item;
  }
  byDate[next.date] = next;
  final merged = byDate.values.toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  final keep = limit < 1 ? 1 : limit;
  if (merged.length > keep) {
    merged.removeRange(0, merged.length - keep);
  }
  return List.unmodifiable(merged);
}

/// 排名历史文件的整体内容：按学号隔离的快照 + 折线图显示开关。
///
/// 开关默认开启；旧缓存没有该字段或文件损坏时回落到默认值。
class AcademicRankHistoryData {
  const AcademicRankHistoryData({
    this.showTrend = true,
    this.byStudent = const {},
  });

  final bool showTrend;
  final Map<String, List<AcademicRankSnapshot>> byStudent;

  /// 某个学号的排名历史；学号为空或没有记录时返回空列表。
  List<AcademicRankSnapshot> snapshotsFor(String studentId) {
    final id = studentId.trim();
    if (id.isEmpty) return const [];
    return byStudent[id] ?? const [];
  }

  /// 写入一条快照；学号为空时原样返回。
  AcademicRankHistoryData withSnapshot(
    String studentId,
    AcademicRankSnapshot snapshot, {
    int limit = maxAcademicRankSnapshots,
  }) {
    final id = studentId.trim();
    if (id.isEmpty) return this;
    final merged = mergeRankSnapshot(
      byStudent[id] ?? const [],
      snapshot,
      limit: limit,
    );
    final map = <String, List<AcademicRankSnapshot>>{...byStudent, id: merged};
    // 超过账号上限时丢最早的账号（Map 保持插入顺序）。
    while (map.length > maxAcademicRankStudents) {
      map.remove(map.keys.first);
    }
    return AcademicRankHistoryData(
      showTrend: showTrend,
      byStudent: Map.unmodifiable(map),
    );
  }

  AcademicRankHistoryData withShowTrend(bool value) => AcademicRankHistoryData(
    showTrend: value,
    byStudent: Map.unmodifiable(byStudent),
  );

  factory AcademicRankHistoryData.fromJson(Map<String, dynamic> json) {
    final showTrend = json['showTrend'];
    final raw = json['byStudent'];
    final byStudent = <String, List<AcademicRankSnapshot>>{};
    if (raw is Map) {
      raw.forEach((key, value) {
        final id = '$key'.trim();
        if (id.isEmpty || value is! List) return;
        final list = <AcademicRankSnapshot>[];
        for (final item in value) {
          if (item is! Map) continue;
          try {
            list.add(
              AcademicRankSnapshot.fromJson(Map<String, dynamic>.from(item)),
            );
          } on FormatException {
            // 单条损坏只丢弃这一条，不影响其余历史。
          }
        }
        if (list.isNotEmpty) {
          list.sort((a, b) => a.date.compareTo(b.date));
          byStudent[id] = List.unmodifiable(list);
        }
      });
    }
    return AcademicRankHistoryData(
      showTrend: showTrend is bool ? showTrend : true,
      byStudent: Map.unmodifiable(byStudent),
    );
  }

  Map<String, dynamic> toJson() => {
    'showTrend': showTrend,
    'byStudent': {
      for (final entry in byStudent.entries)
        entry.key: [for (final item in entry.value) item.toJson()],
    },
  };
}
