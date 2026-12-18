import 'package:flutter/foundation.dart';

/// 奥蓝系统的登录状态。
enum AolanAuthStatus {
  /// 正在用本机保存的会话 Cookie 校验登录态。
  checking,

  /// 未登录或会话已失效，需要输入账号、密码和验证码。
  unauthenticated,

  /// 已登录。
  authenticated,
}

/// 公告分类入口。
///
/// 学校页面有两种筛选方式：GET 地址（[url]）、ASP.NET `__doPostBack`（[eventTarget]），
/// 以及桌面端 `xzdm(y_xdm, y_yhdj, y_stfldm, y_cxy)` 直接设置表单字段后提交（[xzdm]）。
/// 三者至少有一个用来向学校页面发起筛选。
@immutable
class AolanCategory {
  const AolanCategory({
    required this.label,
    this.url,
    this.eventTarget,
    this.eventArgument = '',
    this.xzdm = false,
    this.yXdm = '',
    this.yYhdj = '',
    this.yStfldm = '',
  });

  /// 分类名称，如「最新信息」「教育管理」。
  final String label;

  /// GET 即可打开的筛选地址；已包含主机与相对路径。
  final String? url;

  /// ASP.NET `__doPostBack` 的目标控件。
  final String? eventTarget;

  /// `__doPostBack` 的第二个参数。
  final String eventArgument;

  /// 是否通过页面 `xzdm(...)` 设置筛选隐藏字段后提交。
  final bool xzdm;

  /// `xzdm` 的 `y_xdm` 参数（分类代码）。
  final String yXdm;

  /// `xzdm` 的 `y_yhdj` 参数（用户层级代码）。
  final String yYhdj;

  /// `xzdm` 的 `y_stfldm` 参数（是否分类代码）。
  final String yStfldm;

  @override
  bool operator ==(Object other) =>
      other is AolanCategory &&
      other.label == label &&
      other.url == url &&
      other.eventTarget == eventTarget &&
      other.eventArgument == eventArgument &&
      other.xzdm == xzdm &&
      other.yXdm == yXdm &&
      other.yYhdj == yYhdj &&
      other.yStfldm == yStfldm;

  @override
  int get hashCode => Object.hash(
    label,
    url,
    eventTarget,
    eventArgument,
    xzdm,
    yXdm,
    yYhdj,
    yStfldm,
  );
}

/// 信息汇总页的一条公告。
@immutable
class AolanAnnouncementItem {
  const AolanAnnouncementItem({
    required this.title,
    required this.date,
    this.detailUrl,
  });

  /// 公告标题。
  final String title;

  /// 页面展示的发布日期原文。
  final String date;

  /// 公告详情地址；页面未给出可解析链接时为 `null`。
  final String? detailUrl;
}

/// 信息汇总页的一次完整结果，附带分页与筛选所需的请求上下文。
@immutable
class AolanAnnouncementPage {
  const AolanAnnouncementPage({
    required this.items,
    required this.categories,
    required this.years,
    required this.selectedCategory,
    required this.selectedYear,
    required this.page,
    required this.totalPages,
    required this.totalCount,
    required this.requestUrl,
    required this.formFields,
    this.nextTarget,
    this.prevTarget,
  });

  /// 当前页公告。
  final List<AolanAnnouncementItem> items;

  /// 页面提供的公告分类。
  final List<AolanCategory> categories;

  /// 页面年份下拉框的选项值。
  final List<String> years;

  /// 当前选中的分类名称。
  final String selectedCategory;

  /// 当前选中的年份。
  final String selectedYear;

  /// 当前页码（从 1 开始）。
  final int page;

  /// 总页数，至少为 1。
  final int totalPages;

  /// 总条数；页面没有给出时为 `null`。
  final int? totalCount;

  /// 翻页与切换年份时提交的地址。
  final String requestUrl;

  /// 当前页表单的字段快照，仅用于同一次筛选流程的后续 POST，不落盘。
  final Map<String, String> formFields;

  /// 「下一页」对应的 `__doPostBack` 目标。
  final String? nextTarget;

  /// 「上一页」对应的 `__doPostBack` 目标。
  final String? prevTarget;

  /// 是否还有下一页。
  bool get hasNext => page < totalPages;

  /// 是否还有上一页。
  bool get hasPrev => page > 1;

  /// 按名称查找分类。
  AolanCategory? categoryByLabel(String label) {
    for (final category in categories) {
      if (category.label == label) return category;
    }
    return null;
  }
}

const _aolanArchiveExtensions = {
  'zip',
  'rar',
  '7z',
  'tar',
  'gz',
  'gzip',
  'bz2',
  'xz',
  'zst',
  'tgz',
  'tbz2',
  'txz',
  'cab',
  'iso',
  'lzh',
  'lz',
  'lzma',
};

/// 取文件名里的最后一段小写扩展名；没有扩展名或不是字母数字时返回 `null`。
String? aolanAttachmentExtension(String name) {
  final cleaned = name.trim();
  final dot = cleaned.lastIndexOf('.');
  if (dot <= 0 || dot == cleaned.length - 1) return null;
  final extension = cleaned.substring(dot + 1).toLowerCase();
  if (!RegExp(r'^[a-z0-9]{1,10}$').hasMatch(extension)) return null;
  return extension;
}

/// 文件名或下载地址是否指向压缩包（压缩包不在 App 内解压或打开）。
bool isAolanArchiveName(String name) {
  final extension = aolanAttachmentExtension(name);
  return extension != null && _aolanArchiveExtensions.contains(extension);
}

/// 公告正文里的一个附件。
@immutable
class AolanAttachment {
  const AolanAttachment({required this.name, this.downloadUrl});

  /// 页面显示的附件名称。
  final String name;

  /// 奥蓝下载地址；页面未给出可解析的下载参数时为 `null`。
  final String? downloadUrl;

  /// 是否已解析出下载地址。
  bool get canDownload => downloadUrl != null && downloadUrl!.isNotEmpty;

  /// 是否是压缩包（只提示不支持，不下载也不打开）。
  bool get isArchive => isAolanArchiveName(name);
}

/// 公告正文详情。
@immutable
class AolanAnnouncementDetail {
  const AolanAnnouncementDetail({
    required this.title,
    required this.publishTime,
    required this.body,
    required this.attachments,
  });

  /// 公告标题。
  final String title;

  /// 发布时间原文；未识别到时为空字符串。
  final String publishTime;

  /// 正文纯文本，保留段落与表格行的换行。
  final String body;

  /// 附件列表（含当前登录态下的下载地址）。
  final List<AolanAttachment> attachments;
}

/// 首页「我的消息」中的一条消息。
@immutable
class AolanMessage {
  const AolanMessage({
    required this.title,
    required this.opinion,
    required this.time,
  });

  /// 消息标题。
  final String title;

  /// 辅导员审批意见；没有时为字符串。
  final String opinion;

  /// 消息时间原文。
  final String time;
}

/// 首页抓取结果。
@immutable
class AolanHome {
  const AolanHome({required this.messages});

  /// 「我的消息」列表。
  final List<AolanMessage> messages;
}

/// 学生证页面内容。
@immutable
class AolanStudentCard {
  const AolanStudentCard({
    required this.college,
    required this.className,
    required this.studentId,
    required this.name,
    required this.dorm,
    this.photoUrl,
  });

  /// 学院。
  final String college;

  /// 班级。
  final String className;

  /// 学号。
  final String studentId;

  /// 姓名。
  final String name;

  /// 宿舍。
  final String dorm;

  /// 证件照地址；未识别到时为 `null`。
  final String? photoUrl;
}

/// 只读表单里的一个「项目 / 原值 / 申报值」字段。
@immutable
class AolanFormField {
  const AolanFormField({
    required this.key,
    required this.label,
    required this.originalValue,
    required this.declaredValue,
  });

  /// 字段标识（如 `xbdm`、`fdyspyj`）。
  final String key;

  /// 页面展示的项目名称。
  final String label;

  /// 原值。
  final String originalValue;

  /// 申报值（只读控件当前显示的值）。
  final String declaredValue;

  /// 适合列表展示的合并值：优先申报值，其次原值。
  String get displayValue {
    if (declaredValue.isNotEmpty) return declaredValue;
    return originalValue;
  }
}

/// 页面里没有字段块时的表格兜底。
@immutable
class AolanFormTable {
  const AolanFormTable({required this.headers, required this.rows});

  /// 表头（首行）；为空表示无表头。
  final List<String> headers;

  /// 数据行。
  final List<List<String>> rows;
}

/// 只读表单页面解析结果。
@immutable
class AolanFormPage {
  const AolanFormPage({
    required this.title,
    required this.available,
    required this.notice,
    required this.fields,
    required this.tables,
  });

  /// 页面标题。
  final String title;

  /// 学校是否开放了该功能。
  final bool available;

  /// 未开放或空页时的说明。
  final String? notice;

  /// 「项目 / 原值 / 申报值」字段列表。
  final List<AolanFormField> fields;

  /// 兜底表格数据。
  final List<AolanFormTable> tables;
}

/// 支持在专用 WebView 评分页中填写并提交的测评类型。
enum AolanEvaluationKind {
  counselor('辅导员评测', '辅导员', '/mobile/rsbulid/r_3_3_st_fdyue.aspx'),
  adviser('班主任测评', '班主任', '/mobile/rsbulid/r_3_3_st_bzrcp.aspx'),
  peer('同学互评', '同学', '/txxm/sthp.aspx');

  const AolanEvaluationKind(this.label, this.role, this.pagePath);

  /// 展示名称。
  final String label;

  /// 评分对象角色。
  final String role;

  /// 奥蓝评分页相对路径。
  final String pagePath;
}

/// 只读查看（测评类也支持进入专用页面打分）的服务项静态描述。
@immutable
class AolanFormDefinition {
  const AolanFormDefinition({
    required this.km,
    required this.label,
    required this.description,
    required this.section,
    this.evaluation,
  });

  /// 学校手机版菜单标识，对应 `/mobile/rsbulid/r_3_3_<km>.aspx`。
  final String km;

  /// 展示名称。
  final String label;

  /// 说明文字。
  final String description;

  /// 所属学校菜单分组，如「个人信息」「辅导员评测」。
  final String section;

  /// 非空表示该表单需要打分，可进入专用评分页修改并提交；其余表单保持只读。
  final AolanEvaluationKind? evaluation;

  /// 是否支持打分或重新打分。
  bool get supportsScoring => evaluation != null;
}

/// 首期只读查看的服务项列表，按学校手机版菜单顺序分组。
const List<AolanFormDefinition> aolanForms = [
  AolanFormDefinition(
    km: 'st_jbxg',
    label: '我的基本信息',
    description: '查看学籍、联系方式等基本信息',
    section: '个人信息',
  ),
  AolanFormDefinition(
    km: 'st_jbjt',
    label: '家庭成员信息',
    description: '查看家庭成员登记信息',
    section: '个人信息',
  ),
  AolanFormDefinition(
    km: 'st_jkxxdjb',
    label: '健康信息登记表',
    description: '查看健康信息登记内容',
    section: '个人信息',
  ),
  AolanFormDefinition(
    km: 'st_grqxjl',
    label: '个人求学经历',
    description: '查看个人求学经历记录',
    section: '个人信息',
  ),
  AolanFormDefinition(
    km: 'st_jtda',
    label: '家庭档案',
    description: '查看家庭结构与家庭情况',
    section: '个人信息',
  ),
  AolanFormDefinition(
    km: 'st_jjrqx',
    label: '节假日去向',
    description: '查看节假日去向登记与审批意见',
    section: '事务大厅',
  ),
  AolanFormDefinition(
    km: 'st_xsqj',
    label: '学生请假',
    description: '查看请假申请与审批进度',
    section: '事务大厅',
  ),
  AolanFormDefinition(
    km: 'st_hjlx',
    label: '寒假留校申请',
    description: '查看寒假留校申请状态',
    section: '事务大厅',
  ),
  AolanFormDefinition(
    km: 'st_sjlxsq',
    label: '暑假留校申请',
    description: '查看暑假留校申请状态',
    section: '事务大厅',
  ),
  AolanFormDefinition(
    km: 'st_knrd',
    label: '困难生认定',
    description: '查看困难生认定申请状态',
    section: '资助',
  ),
  AolanFormDefinition(
    km: 'st_mzpy',
    label: '民主评议',
    description: '查看民主评议填写状态',
    section: '资助',
  ),
  AolanFormDefinition(
    km: 'st_fzxzz',
    label: '发展型资助',
    description: '查看发展型资助申请状态',
    section: '资助',
  ),
  AolanFormDefinition(
    km: 'st_qzsq',
    label: '勤助申请',
    description: '查看勤工助学申请与审批状态',
    section: '勤工助学',
  ),
  AolanFormDefinition(
    km: 'st_gwyp',
    label: '岗位应聘',
    description: '查看已发布的岗位信息',
    section: '勤工助学',
  ),
  AolanFormDefinition(
    km: 'st_hp_zh',
    label: '同学互评',
    description: '查看综合测评同学互评，进入专用页面填写并提交',
    section: '学业学风',
    evaluation: AolanEvaluationKind.peer,
  ),
  AolanFormDefinition(
    km: 'st_xscgdj',
    label: '学生成果登记',
    description: '查看学生成果登记与审批状态',
    section: '学业学风',
  ),
  AolanFormDefinition(
    km: 'st_xskyjz',
    label: '学生考研进展',
    description: '查看考研意向与报名进展',
    section: '学业学风',
  ),
  AolanFormDefinition(
    km: 'st_xsgb',
    label: '学生工作',
    description: '查看学生工作任职与经历',
    section: '成长记录',
  ),
  AolanFormDefinition(
    km: 'st_jnzc',
    label: '技能专长',
    description: '查看技能证书与专长登记',
    section: '成长记录',
  ),
  AolanFormDefinition(
    km: 'st_kcjl',
    label: '科技创新记录',
    description: '查看科技创新奖项记录',
    section: '成长记录',
  ),
  AolanFormDefinition(
    km: 'st_zsjsjl',
    label: '知识竞赛记录',
    description: '查看知识竞赛获奖记录',
    section: '成长记录',
  ),
  AolanFormDefinition(
    km: 'st_wtjsjl',
    label: '文体竞赛记录',
    description: '查看文体竞赛获奖记录',
    section: '成长记录',
  ),
  AolanFormDefinition(
    km: 'st_rcgldj',
    label: '日常管理登记',
    description: '查看日常管理登记内容',
    section: '成长记录',
  ),
  AolanFormDefinition(
    km: 'st_fdyue',
    label: '辅导员评测',
    description: '查看辅导员测评指标，进入专用页面打分或重新打分',
    section: '辅导员评测',
    evaluation: AolanEvaluationKind.counselor,
  ),
  AolanFormDefinition(
    km: 'st_bzrcp',
    label: '班主任测评',
    description: '查看班主任测评指标，进入专用页面打分或重新打分',
    section: '辅导员评测',
    evaluation: AolanEvaluationKind.adviser,
  ),
];
