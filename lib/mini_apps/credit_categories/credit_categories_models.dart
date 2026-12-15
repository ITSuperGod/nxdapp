import '../../core/credit_format.dart';

/// 学分分类里的一门课程（来自节点 `checkCourseVOS` 或 `data`）。
class CreditCourse {
  const CreditCourse({
    required this.name,
    required this.credit,
    required this.nature,
    required this.term,
    required this.passed,
  });

  final String name;
  final double? credit;
  final String nature;
  final String term;

  /// true 已通过，false 未通过，null 未给出。
  final bool? passed;

  /// 是否已修读通过。
  bool get isPassed => passed == true;

  /// 是否明确未通过（未修读）。
  bool get isFailed => passed == false;

  String get creditText =>
      credit == null ? '--' : '${formatCreditValue(credit!)} 学分';

  factory CreditCourse.fromCheckCourse(Map<String, dynamic> json) {
    String text(Object? value) => value == null ? '' : value.toString().trim();
    final term = json['schoolYearTerms'];
    return CreditCourse(
      name: text(json['courseName']),
      credit: parseCreditValue(json['credit']),
      nature: text(json['courseNature']),
      term: term is List
          ? term
                .map((item) => '$item'.trim())
                .where((s) => s.isNotEmpty)
                .join('、')
          : text(term),
      passed: json['passed'] is bool ? json['passed'] as bool : null,
    );
  }

  factory CreditCourse.fromDataRow(Map<String, dynamic> json) {
    String text(Object? value) => value == null ? '' : value.toString().trim();
    final status = text(json['SFJG']);
    final bool? passed = status.isEmpty
        ? null
        : const {'是', '合格', '通过', '及格'}.contains(status)
        ? true
        : const {'否', '不合格', '不通过', '不及格'}.contains(status)
        ? false
        : null;
    return CreditCourse(
      name: text(json['KCM']),
      credit: parseCreditValue(json['XF']),
      nature: text(json['KCXZDM_DISPLAY']),
      term: text(json['XKXNXQDM_DISPLAY']).isNotEmpty
          ? text(json['XKXNXQDM_DISPLAY'])
          : text(json['CJXNXQDM_DISPLAY']),
      passed: passed,
    );
  }

  factory CreditCourse.fromJson(Map<String, dynamic> json) => CreditCourse(
    name: (json['name'] ?? '').toString(),
    credit: parseCreditValue(json['credit']),
    nature: (json['nature'] ?? '').toString(),
    term: (json['term'] ?? '').toString(),
    passed: json['passed'] is bool ? json['passed'] as bool : null,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'credit': credit,
    'nature': nature,
    'term': term,
    'passed': passed,
  };
}

/// 学业监测返回的一个学分要求节点（顶层要求与各级子类共用同一结构）。
class CreditCategory {
  const CreditCategory({
    required this.id,
    required this.name,
    required this.categoryName,
    required this.requiredCredits,
    required this.earnedCredits,
    required this.takenCredits,
    required this.children,
    required this.courses,
  });

  final String id;
  final String name;
  final String categoryName;

  /// 毕业要求学分（`creditsRequired`）；接口未给出时为 null。
  final double? requiredCredits;

  /// 已获学分：优先取节点 `creditsEarned`，缺失时回落 `creditsTaken`。
  final double earnedCredits;

  /// 已修学分（`creditsTaken`），用于兼容旧口径与对照。
  final double? takenCredits;

  final List<CreditCategory> children;
  final List<CreditCourse> courses;

  /// 距离要求还差多少学分；未设置要求或已达标为 0。
  double get gap {
    final required = requiredCredits;
    if (required == null || required <= 0) return 0;
    final value = required - earnedCredits;
    return value > 0 ? value : 0;
  }

  /// 是否有硬性学分要求（要求值存在且大于 0）。
  bool get hasRequirement {
    final required = requiredCredits;
    return required != null && required > 0;
  }

  /// 是否已达标：有针对性要求且已获不少于要求。
  bool get isMet {
    final required = requiredCredits;
    return required != null && required > 0 && earnedCredits + 1e-9 >= required;
  }

  /// 有硬性要求但已获学分尚未达到要求。
  bool get isUnmet => hasRequirement && !isMet;

  /// 进度条比例，永远是 0~1 的有限值。
  double get progress {
    final required = requiredCredits;
    if (required == null || required <= 0) return 0;
    final ratio = earnedCredits / required;
    if (!ratio.isFinite) return 0;
    return ratio.clamp(0.0, 1.0);
  }

  bool get hasDetails => children.isNotEmpty || courses.isNotEmpty;

  String get requiredText =>
      requiredCredits == null ? '--' : formatCreditValue(requiredCredits!);

  String get earnedText => formatCreditValue(earnedCredits);

  String get gapText {
    final required = requiredCredits;
    if (required == null) return '要求待定';
    if (required <= 0) return '无硬性要求';
    return isMet ? '已达标' : '还差 ${formatCreditValue(gap)} 学分';
  }

  factory CreditCategory.fromApi(
    Map<String, dynamic> json, {
    required String name,
  }) {
    String text(Object? value) => value == null ? '' : value.toString().trim();
    final required = parseCreditValue(json['creditsRequired']);
    final taken = parseCreditValue(json['creditsTaken']);
    final earnedRaw = parseCreditValue(json['creditsEarned']);
    final earned = earnedRaw ?? taken ?? 0;
    final childrenRaw = json['children'];
    final children = <CreditCategory>[];
    if (childrenRaw is List) {
      for (final item in childrenRaw) {
        if (item is Map) {
          final map = Map<String, dynamic>.from(item);
          children.add(CreditCategory.fromApi(map, name: text(map['name'])));
        }
      }
    }
    final courses = <CreditCourse>[];
    final checkRaw = json['checkCourseVOS'];
    final check = checkRaw is List
        ? checkRaw.whereType<Map>().map(Map<String, dynamic>.from).toList()
        : const <Map<String, dynamic>>[];
    if (check.isNotEmpty) {
      for (final item in check) {
        courses.add(CreditCourse.fromCheckCourse(item));
      }
    } else {
      final dataRaw = json['data'];
      if (dataRaw is List) {
        for (final item in dataRaw) {
          if (item is Map) {
            courses.add(
              CreditCourse.fromDataRow(Map<String, dynamic>.from(item)),
            );
          }
        }
      }
    }
    final nodeName = name.isNotEmpty
        ? name
        : text(json['name']).isNotEmpty
        ? text(json['name'])
        : text(json['courseCategoryName']);
    return CreditCategory(
      id: text(json['id']),
      name: nodeName.isEmpty ? '未命名分类' : nodeName,
      categoryName: text(json['courseCategoryName']).isNotEmpty
          ? text(json['courseCategoryName'])
          : nodeName,
      requiredCredits: required,
      earnedCredits: earned,
      takenCredits: taken,
      children: List.unmodifiable(children),
      courses: List.unmodifiable(courses),
    );
  }

  factory CreditCategory.fromJson(Map<String, dynamic> json) {
    final childrenRaw = json['children'];
    final coursesRaw = json['courses'];
    return CreditCategory(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      categoryName: (json['categoryName'] ?? '').toString(),
      requiredCredits: parseCreditValue(json['requiredCredits']),
      earnedCredits: parseCreditValue(json['earnedCredits']) ?? 0,
      takenCredits: parseCreditValue(json['takenCredits']),
      children: List.unmodifiable([
        if (childrenRaw is List)
          for (final item in childrenRaw)
            if (item is Map)
              CreditCategory.fromJson(Map<String, dynamic>.from(item)),
      ]),
      courses: List.unmodifiable([
        if (coursesRaw is List)
          for (final item in coursesRaw)
            if (item is Map)
              CreditCourse.fromJson(Map<String, dynamic>.from(item)),
      ]),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'categoryName': categoryName,
    'requiredCredits': requiredCredits,
    'earnedCredits': earnedCredits,
    'takenCredits': takenCredits,
    'children': children.map((child) => child.toJson()).toList(),
    'courses': courses.map((course) => course.toJson()).toList(),
  };
}

/// 学业监测「学分分类」结果：本人方案名称、总要求与各分类。
class CreditCategoriesOverview {
  const CreditCategoriesOverview({
    required this.planId,
    required this.planName,
    required this.root,
    required this.calculatedTime,
    required this.outOfProgramCredits,
    required this.fetchedAt,
  });

  final String planId;
  final String planName;

  /// 培养方案学分要求根节点；顶层分类在 [categories]。
  final CreditCategory? root;

  /// 教务统计时间（`calculatedTime` 原始文本）。
  final String calculatedTime;

  /// 方案外已获学分（`outEducationalProgramCompletedCredits`）。
  final double? outOfProgramCredits;

  final DateTime fetchedAt;

  List<CreditCategory> get categories => root?.children ?? const [];

  double? get requiredCredits => root?.requiredCredits;

  double get earnedCredits => root?.earnedCredits ?? 0;

  double get gap => root?.gap ?? 0;

  bool get isMet => root?.isMet ?? false;

  double get progress => root?.progress ?? 0;

  /// 由两次接口响应组装；结构不完整时抛 [FormatException]。
  factory CreditCategoriesOverview.fromApi({
    required Map<String, dynamic> planInfo,
    required Map<String, dynamic> datas,
    required DateTime fetchedAt,
  }) {
    final fanbx = datas['fanbx'];
    if (fanbx is! Map) {
      throw const FormatException('学业监测响应缺少学分要求树');
    }
    final rootMap = Map<String, dynamic>.from(fanbx);
    final root = CreditCategory.fromApi(rootMap, name: '毕业要求');
    final planId = (planInfo['PYFADM'] ?? '').toString().trim();
    final planName = (planInfo['PYFAMC'] ?? rootMap['name'] ?? '')
        .toString()
        .trim();
    return CreditCategoriesOverview(
      planId: planId,
      planName: planName,
      root: root,
      calculatedTime: (datas['calculatedTime'] ?? '').toString().trim(),
      outOfProgramCredits: parseCreditValue(
        datas['outEducationalProgramCompletedCredits'],
      ),
      fetchedAt: fetchedAt,
    );
  }

  factory CreditCategoriesOverview.fromJson(
    Map<String, dynamic> json, {
    required DateTime fetchedAt,
  }) {
    final rootRaw = json['root'];
    return CreditCategoriesOverview(
      planId: (json['planId'] ?? '').toString(),
      planName: (json['planName'] ?? '').toString(),
      root: rootRaw is Map
          ? CreditCategory.fromJson(Map<String, dynamic>.from(rootRaw))
          : null,
      calculatedTime: (json['calculatedTime'] ?? '').toString(),
      outOfProgramCredits: parseCreditValue(json['outOfProgramCredits']),
      fetchedAt: fetchedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'planId': planId,
    'planName': planName,
    'root': root?.toJson(),
    'calculatedTime': calculatedTime,
    'outOfProgramCredits': outOfProgramCredits,
    'fetchedAt': fetchedAt.toIso8601String(),
  };
}
