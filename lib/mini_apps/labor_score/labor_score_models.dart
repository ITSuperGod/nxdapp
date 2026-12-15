/// 劳动教育平台「学生成绩」（`ResultManage/StudentResult`）表格里本人的一行：
/// 官方核算出来的劳动积分，按批次生成，带核算日期与确认 / 归档状态。
///
/// 全是页面单元格文本，原样保留，格式化交给展示层。
class LaborResult {
  const LaborResult({
    required this.theory,
    required this.life,
    required this.service,
    required this.majorCourse,
    required this.majorContest,
    required this.majorTotal,
    required this.total,
    required this.confirmed,
    required this.updatedAt,
    required this.filed,
    required this.filedAt,
  });

  /// 理论积分。
  final String theory;

  /// 生活劳动。
  final String life;

  /// 服务劳动。
  final String service;

  /// 专业劳动课程积分。
  final String majorCourse;

  /// 竞赛积分。
  final String majorContest;

  /// 专业劳动（隐藏列，= 课程 + 竞赛）。
  final String majorTotal;

  /// 总积分。
  final String total;

  /// 是否确认，页面给「是」/「否」。
  final String confirmed;

  /// 更新（核算）日期，如「2026-06-30 16:25:27」。
  final String updatedAt;

  /// 是否归档，「是」/「否」。
  final String filed;

  /// 归档时间。
  final String filedAt;

  bool get isConfirmed => confirmed == '是';
  bool get isFiled => filed == '是';

  /// 核算日期只留到「月-日」，卡片上够用；解析不了就原样返回。
  String get updatedShort {
    final m = RegExp(r'^\d{4}-(\d{2}-\d{2})').firstMatch(updatedAt);
    return m?.group(1) ?? updatedAt;
  }

  factory LaborResult.fromRow(Map<String, String> row) {
    String s(String key) => (row[key] ?? '').trim();
    return LaborResult(
      theory: s('理论积分'),
      life: s('生活劳动'),
      service: s('服务劳动'),
      majorCourse: s('专业劳动课程积分'),
      majorContest: s('竞赛积分'),
      majorTotal: s('专业劳动'),
      total: s('总积分'),
      confirmed: s('是否确认'),
      updatedAt: s('更新日期'),
      filed: s('是否归档'),
      filedAt: s('归档时间'),
    );
  }

  factory LaborResult.fromJson(Map<String, dynamic> json) {
    String s(String key) => (json[key] ?? '').toString().trim();
    return LaborResult(
      theory: s('theory'),
      life: s('life'),
      service: s('service'),
      majorCourse: s('majorCourse'),
      majorContest: s('majorContest'),
      majorTotal: s('majorTotal'),
      total: s('total'),
      confirmed: s('confirmed'),
      updatedAt: s('updatedAt'),
      filed: s('filed'),
      filedAt: s('filedAt'),
    );
  }

  Map<String, dynamic> toJson() => {
    'theory': theory,
    'life': life,
    'service': service,
    'majorCourse': majorCourse,
    'majorContest': majorContest,
    'majorTotal': majorTotal,
    'total': total,
    'confirmed': confirmed,
    'updatedAt': updatedAt,
    'filed': filed,
    'filedAt': filedAt,
  };
}

/// 专业劳动积分汇总页（`ZYLDScoreHZ`）本人的一行。
class LaborMajorLive {
  const LaborMajorLive({
    required this.course,
    required this.contest,
    required this.total,
  });

  /// 专业劳动课程积分。
  final String course;

  /// 竞赛项目积分。
  final String contest;

  /// 专业劳动累计积分。
  final String total;

  factory LaborMajorLive.fromRow(Map<String, String> row) {
    String s(String key) => (row[key] ?? '').trim();
    return LaborMajorLive(
      course: s('专业劳动课程积分'),
      contest: s('竞赛项目积分'),
      total: s('专业劳动累计积分'),
    );
  }

  factory LaborMajorLive.fromJson(Map<String, dynamic> json) {
    String s(String key) => (json[key] ?? '').toString().trim();
    return LaborMajorLive(
      course: s('course'),
      contest: s('contest'),
      total: s('total'),
    );
  }

  Map<String, dynamic> toJson() => {
    'course': course,
    'contest': contest,
    'total': total,
  };
}

/// 生活 / 服务劳动明细里的一条活动记录。
///
/// 只保留活动本身的信息；页面上的学号、姓名等个人字段不进入模型和缓存。
class LaborActivity {
  const LaborActivity({
    required this.name,
    required this.category,
    required this.score,
    required this.time,
    required this.college,
  });

  /// 活动名称。
  final String name;

  /// 活动类别。
  final String category;

  /// 认定积分。
  final String score;

  /// 活动时间。
  final String time;

  /// 所属学院（页面单元格为空时可用隐藏字段兜底）。
  final String college;

  factory LaborActivity.fromRow(
    Map<String, String> row, {
    Map<String, String> hidden = const {},
  }) {
    String first(Iterable<String> values) {
      for (final value in values) {
        final trimmed = value.trim();
        if (trimmed.isNotEmpty) return trimmed;
      }
      return '';
    }

    return LaborActivity(
      name: first([row['活动名称'] ?? '', hidden['ActivityName'] ?? '']),
      category: first([
        row['活动类别'] ?? '',
        hidden['ActivityCategory'] ?? '',
        hidden['ActivityLevelText'] ?? '',
        hidden['ActivityLevel'] ?? '',
      ]),
      score: first([row['认定积分'] ?? '']),
      time: first([row['活动时间'] ?? '']),
      college: first([row['所属学院'] ?? '', hidden['XueYuanName'] ?? '']),
    );
  }

  factory LaborActivity.fromJson(Map<String, dynamic> json) => LaborActivity(
    name: (json['name'] ?? '').toString(),
    category: (json['category'] ?? '').toString(),
    score: (json['score'] ?? '').toString(),
    time: (json['time'] ?? '').toString(),
    college: (json['college'] ?? '').toString(),
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'category': category,
    'score': score,
    'time': time,
    'college': college,
  };
}

/// 积分变动记录里的一条记录。
class LaborChangeLog {
  const LaborChangeLog({
    required this.name,
    required this.before,
    required this.after,
    required this.time,
  });

  /// 积分名称。
  final String name;

  /// 更新前。
  final String before;

  /// 更新后。
  final String after;

  /// 更新时间。
  final String time;

  factory LaborChangeLog.fromRow(Map<String, String> row) => LaborChangeLog(
    name: (row['积分名称'] ?? '').trim(),
    before: (row['更新前'] ?? '').trim(),
    after: (row['更新后'] ?? '').trim(),
    time: (row['更新时间'] ?? '').trim(),
  );

  factory LaborChangeLog.fromJson(Map<String, dynamic> json) => LaborChangeLog(
    name: (json['name'] ?? '').toString(),
    before: (json['before'] ?? '').toString(),
    after: (json['after'] ?? '').toString(),
    time: (json['time'] ?? '').toString(),
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'before': before,
    'after': after,
    'time': time,
  };
}

/// 劳动积分：官方核算结果 + 三个分项页面的实时统计。
///
/// 核算结果是按批次生成的快照（有「更新日期」），实时统计是各分项页面当下的
/// 数字，两者可能不一致——新参加的活动往往先出现在实时统计里。卡片只看核算
/// 结果，详情页把两者并列。
class LaborScore {
  const LaborScore({
    required this.official,
    required this.liveLife,
    required this.liveService,
    required this.liveMajor,
    required this.fetchedAt,
    this.lifeActivities,
    this.serviceActivities,
    this.changeLog,
  });

  /// 官方核算；平台还没为本人生成过结果时为 null。
  final LaborResult? official;

  /// 生活劳动活动的实时总积分；页面没给出本人的行时为 null。
  final String? liveLife;

  /// 服务劳动活动的实时总积分。
  final String? liveService;

  /// 专业劳动实时汇总；页面「暂无数据」时为 null。
  final LaborMajorLive? liveMajor;

  /// 生活劳动活动明细；null 表示明细页未取到或本次降级，空列表表示确无记录。
  final List<LaborActivity>? lifeActivities;

  /// 服务劳动活动明细；null 表示明细页未取到或本次降级，空列表表示确无记录。
  final List<LaborActivity>? serviceActivities;

  /// 积分变动记录；null 表示未取到或本次降级。
  final List<LaborChangeLog>? changeLog;

  final DateTime fetchedAt;

  factory LaborScore.fromRows({
    required List<Map<String, String>> result,
    required List<Map<String, String>>? life,
    required List<Map<String, String>>? service,
    required List<Map<String, String>>? major,
    required DateTime fetchedAt,
    List<LaborActivity>? lifeActivities,
    List<LaborActivity>? serviceActivities,
    List<LaborChangeLog>? changeLog,
  }) {
    String? total(List<Map<String, String>>? rows) =>
        rows == null || rows.isEmpty ? null : rows.first['总积分']?.trim();
    return LaborScore(
      official: result.isEmpty ? null : LaborResult.fromRow(result.first),
      liveLife: total(life),
      liveService: total(service),
      liveMajor: major == null || major.isEmpty
          ? null
          : LaborMajorLive.fromRow(major.first),
      fetchedAt: fetchedAt,
      lifeActivities: lifeActivities,
      serviceActivities: serviceActivities,
      changeLog: changeLog,
    );
  }

  factory LaborScore.fromJson(
    Map<String, dynamic> json, {
    required DateTime fetchedAt,
  }) {
    final official = json['official'];
    final major = json['liveMajor'];
    List<T>? list<T>(Object? raw, T Function(Map<String, dynamic>) parse) {
      if (raw is! List) return null;
      return [
        for (final item in raw)
          if (item is Map) parse(Map<String, dynamic>.from(item)),
      ];
    }

    return LaborScore(
      official: official is Map<String, dynamic>
          ? LaborResult.fromJson(official)
          : null,
      liveLife: json['liveLife']?.toString(),
      liveService: json['liveService']?.toString(),
      liveMajor: major is Map<String, dynamic>
          ? LaborMajorLive.fromJson(major)
          : null,
      fetchedAt: fetchedAt,
      lifeActivities: list(json['lifeActivities'], LaborActivity.fromJson),
      serviceActivities: list(
        json['serviceActivities'],
        LaborActivity.fromJson,
      ),
      changeLog: list(json['changeLog'], LaborChangeLog.fromJson),
    );
  }

  Map<String, dynamic> toJson() => {
    'official': official?.toJson(),
    'liveLife': liveLife,
    'liveService': liveService,
    'liveMajor': liveMajor?.toJson(),
    'lifeActivities': lifeActivities?.map((item) => item.toJson()).toList(),
    'serviceActivities': serviceActivities
        ?.map((item) => item.toJson())
        .toList(),
    'changeLog': changeLog?.map((item) => item.toJson()).toList(),
    'fetchedAt': fetchedAt.toIso8601String(),
  };
}
