import '../../core/academic/course_credits.dart';
import '../../core/credit_format.dart';

/// 培养计划课程对照成绩后的学分获得状态。
enum AcademicPlanCourseCreditStatus {
  /// 成绩中已有及格记录，已获得该课程学分。
  earned,

  /// 成绩数据可用，但尚无及格记录（未修读、未通过或尚未出分）。
  notEarned,

  /// 成绩数据不可用，无法判断。
  unknown,
}

/// 培养计划里的一门课程（对应 `kzkccx` 的一行）。
class AcademicPlanCourse {
  const AcademicPlanCourse({
    required this.name,
    required this.code,
    required this.credit,
    required this.termCode,
    required this.termDisplay,
    required this.studyTerm,
    required this.groupName,
    required this.nature,
    required this.category,
    required this.college,
    required this.order,
    required this.isMajor,
    required this.note,
  });

  final String name;
  final String code;
  final double? credit;

  /// 开课学期代码，如 `2025-2026-1`。
  final String termCode;

  /// 开课学期展示文本，如 `2025-2026-1`。
  final String termDisplay;

  /// 建议修读学期（`XDXQ`），1~8。
  final int? studyTerm;

  /// 课组名称（`KZM`）。
  final String groupName;

  /// 课程性质（`KCXZDM_DISPLAY`）。
  final String nature;

  /// 课程类别（`KCLBDM_DISPLAY`）。
  final String category;

  /// 开课单位（`KKDWDM_DISPLAY`）。
  final String college;

  /// 排序号（`PX`）。
  final int? order;

  /// 是否主干课程（`SFZGKC`）。
  final bool isMajor;

  /// 备注（`BZ`）。
  final String note;

  /// 对照已获学分课程判断本课程的获得状态。
  ///
  /// [earnedCourses] 为 null 表示成绩数据不可用；空列表表示成绩可用但尚无
  /// 及格课程。优先按课程号匹配，课程号任一方缺失时再按课程名匹配。
  AcademicPlanCourseCreditStatus creditStatus(
    Iterable<EarnedCourse>? earnedCourses,
  ) {
    if (earnedCourses == null) return AcademicPlanCourseCreditStatus.unknown;
    final ownCode = _normalizeCourseCode(code);
    final ownName = _normalizeCourseName(name);
    for (final earned in earnedCourses) {
      final earnedCode = _normalizeCourseCode(earned.code);
      if (ownCode.isNotEmpty && earnedCode.isNotEmpty) {
        if (ownCode == earnedCode) {
          return AcademicPlanCourseCreditStatus.earned;
        }
        continue;
      }
      if (ownName.isNotEmpty && ownName == _normalizeCourseName(earned.name)) {
        return AcademicPlanCourseCreditStatus.earned;
      }
    }
    return AcademicPlanCourseCreditStatus.notEarned;
  }

  String get creditText =>
      credit == null ? '--' : '${formatCreditValue(credit!)} 学分';

  factory AcademicPlanCourse.fromApi(Map<String, dynamic> json) {
    String text(Object? value) => value == null ? '' : value.toString().trim();
    final major = text(json['SFZGKC']);
    return AcademicPlanCourse(
      name: text(json['KCM']),
      code: text(json['KCH']),
      credit: parseCreditValue(json['XF']),
      termCode: text(json['XNXQ']),
      termDisplay: text(json['XNXQ_DISPLAY']),
      studyTerm: int.tryParse(text(json['XDXQ'])),
      groupName: text(json['KZM']),
      nature: text(json['KCXZDM_DISPLAY']),
      category: text(json['KCLBDM_DISPLAY']),
      college: text(json['KKDWDM_DISPLAY']),
      order: int.tryParse(text(json['PX'])),
      isMajor: major == '是' || major == '1' || major.toLowerCase() == 'true',
      note: text(json['BZ']),
    );
  }

  factory AcademicPlanCourse.fromJson(Map<String, dynamic> json) =>
      AcademicPlanCourse(
        name: (json['name'] ?? '').toString(),
        code: (json['code'] ?? '').toString(),
        credit: parseCreditValue(json['credit']),
        termCode: (json['termCode'] ?? '').toString(),
        termDisplay: (json['termDisplay'] ?? '').toString(),
        studyTerm: int.tryParse('${json['studyTerm'] ?? ''}'),
        groupName: (json['groupName'] ?? '').toString(),
        nature: (json['nature'] ?? '').toString(),
        category: (json['category'] ?? '').toString(),
        college: (json['college'] ?? '').toString(),
        order: int.tryParse('${json['order'] ?? ''}'),
        isMajor: json['isMajor'] == true,
        note: (json['note'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
    'name': name,
    'code': code,
    'credit': credit,
    'termCode': termCode,
    'termDisplay': termDisplay,
    'studyTerm': studyTerm,
    'groupName': groupName,
    'nature': nature,
    'category': category,
    'college': college,
    'order': order,
    'isMajor': isMajor,
    'note': note,
  };
}

/// 培养计划按学期分组后的一个学期。
class AcademicPlanTerm {
  const AcademicPlanTerm({
    required this.code,
    required this.display,
    required this.courses,
  });

  final String code;
  final String display;
  final List<AcademicPlanCourse> courses;

  int get count => courses.length;

  /// 本学期计划课程学分合计（无法解析的学分按 0 计）。
  double get totalCredits =>
      courses.fold(0.0, (sum, course) => sum + (course.credit ?? 0));

  String get creditsText => formatCreditValue(totalCredits);

  factory AcademicPlanTerm.fromJson(Map<String, dynamic> json) {
    final coursesRaw = json['courses'];
    return AcademicPlanTerm(
      code: (json['code'] ?? '').toString(),
      display: (json['display'] ?? '').toString(),
      courses: List.unmodifiable([
        if (coursesRaw is List)
          for (final item in coursesRaw)
            if (item is Map)
              AcademicPlanCourse.fromJson(Map<String, dynamic>.from(item)),
      ]),
    );
  }

  Map<String, dynamic> toJson() => {
    'code': code,
    'display': display,
    'courses': courses.map((course) => course.toJson()).toList(),
  };
}

/// 登录后教务绑定到本人的官方培养计划。
class AcademicPlan {
  const AcademicPlan({
    required this.planId,
    required this.name,
    required this.major,
    required this.grade,
    required this.educationType,
    required this.department,
    required this.durationYears,
    required this.minCredits,
    required this.completedCredits,
    required this.terms,
    required this.fetchedAt,
  });

  final String planId;

  /// 培养方案完整名称。
  final String name;
  final String major;
  final String grade;
  final String educationType;
  final String department;

  /// 学制（年，`XZNX`）。
  final double? durationYears;

  /// 最低修读学分（`ZSYQXF`）。
  final double? minCredits;

  /// 已修学分（`YWCXF`）。
  final double? completedCredits;

  final List<AcademicPlanTerm> terms;
  final DateTime fetchedAt;

  int get courseCount =>
      terms.fold(0, (sum, term) => sum + term.courses.length);

  double get totalPlannedCredits =>
      terms.fold(0.0, (sum, term) => sum + term.totalCredits);

  String get minCreditsText =>
      minCredits == null ? '--' : '${formatCreditValue(minCredits!)} 学分';

  String get completedCreditsText => completedCredits == null
      ? '--'
      : '${formatCreditValue(completedCredits!)} 学分';

  /// 由个人方案接口、方案详情（可选）与计划课程列表组装。
  ///
  /// 方案基本信息里没有 `PYFADM` 时抛 [FormatException]，由 API 层转换为
  /// 诊断异常。
  factory AcademicPlan.fromApi({
    required Map<String, dynamic> personal,
    required Map<String, dynamic>? detail,
    required List<Map<String, dynamic>> courses,
    required DateTime fetchedAt,
  }) {
    String text(Object? value) => value == null ? '' : value.toString().trim();
    String first(Iterable<String> values) {
      for (final value in values) {
        if (value.isNotEmpty) return value;
      }
      return '';
    }

    final planId = first([text(personal['PYFADM']), text(detail?['PYFADM'])]);
    if (planId.isEmpty) {
      throw const FormatException('个人培养方案缺少方案编号');
    }
    final name = first([text(personal['PYFAMC']), text(detail?['PYFAMC'])]);

    // 按学期分组：优先用 XNXQ，缺失时用展示文本，避免不同格式拆成两学期。
    final grouped = <String, _TermBucket>{};
    for (final raw in courses) {
      final course = AcademicPlanCourse.fromApi(raw);
      final code = course.termCode;
      final display = course.termDisplay;
      final key = code.isNotEmpty
          ? code
          : display.isNotEmpty
          ? display
          : '未安排学期';
      final bucket = grouped.putIfAbsent(
        key,
        () => _TermBucket(
          key,
          display.isNotEmpty ? display : (code.isNotEmpty ? code : '未安排学期'),
        ),
      );
      bucket.courses.add(course);
    }

    final keys = grouped.keys.toList()
      ..sort((a, b) {
        if (a == '未安排学期') return 1;
        if (b == '未安排学期') return -1;
        return a.compareTo(b);
      });
    final terms = <AcademicPlanTerm>[];
    for (final key in keys) {
      final bucket = grouped[key]!;
      bucket.courses.sort((a, b) {
        final term = (a.studyTerm ?? 999).compareTo(b.studyTerm ?? 999);
        if (term != 0) return term;
        final order = (a.order ?? 9999).compareTo(b.order ?? 9999);
        if (order != 0) return order;
        return a.name.compareTo(b.name);
      });
      terms.add(
        AcademicPlanTerm(
          code: bucket.code,
          display: bucket.display,
          courses: List.unmodifiable(bucket.courses),
        ),
      );
    }

    return AcademicPlan(
      planId: planId,
      name: name.isEmpty ? '本人培养方案' : name,
      major: first([
        text(personal['ZYDM_DISPLAY']),
        text(detail?['ZYDM_DISPLAY']),
      ]),
      grade: first([
        text(personal['XZNJ_DISPLAY']),
        text(detail?['NJDM_DISPLAY']),
      ]),
      educationType: first([
        text(personal['XDLXDM_DISPLAY']),
        text(detail?['XDLXDM_DISPLAY']),
      ]),
      department: first([
        text(personal['YXDM_DISPLAY']),
        text(detail?['DWDM_DISPLAY']),
      ]),
      durationYears: parseCreditValue(detail?['XZNX'] ?? personal['XZNX']),
      minCredits: parseCreditValue(personal['ZSYQXF'] ?? detail?['ZSYQXF']),
      completedCredits: parseCreditValue(personal['YWCXF'] ?? detail?['YWCXF']),
      terms: List.unmodifiable(terms),
      fetchedAt: fetchedAt,
    );
  }

  factory AcademicPlan.fromJson(
    Map<String, dynamic> json, {
    required DateTime fetchedAt,
  }) {
    final termsRaw = json['terms'];
    return AcademicPlan(
      planId: (json['planId'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      major: (json['major'] ?? '').toString(),
      grade: (json['grade'] ?? '').toString(),
      educationType: (json['educationType'] ?? '').toString(),
      department: (json['department'] ?? '').toString(),
      durationYears: parseCreditValue(json['durationYears']),
      minCredits: parseCreditValue(json['minCredits']),
      completedCredits: parseCreditValue(json['completedCredits']),
      terms: List.unmodifiable([
        if (termsRaw is List)
          for (final item in termsRaw)
            if (item is Map)
              AcademicPlanTerm.fromJson(Map<String, dynamic>.from(item)),
      ]),
      fetchedAt: fetchedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'planId': planId,
    'name': name,
    'major': major,
    'grade': grade,
    'educationType': educationType,
    'department': department,
    'durationYears': durationYears,
    'minCredits': minCredits,
    'completedCredits': completedCredits,
    'terms': terms.map((term) => term.toJson()).toList(),
    'fetchedAt': fetchedAt.toIso8601String(),
  };
}

class _TermBucket {
  _TermBucket(this.code, this.display);

  final String code;
  final String display;
  final List<AcademicPlanCourse> courses = [];
}

String _normalizeCourseCode(String value) =>
    value.replaceAll(RegExp(r'\s+'), '').toUpperCase();

String _normalizeCourseName(String value) =>
    value.replaceAll(RegExp(r'\s+'), '').toLowerCase();
