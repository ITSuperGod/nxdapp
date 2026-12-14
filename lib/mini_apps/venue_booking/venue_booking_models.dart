/// 场馆预约的数据模型与纯解析逻辑。
///
/// 这里不依赖 Flutter，便于单测覆盖规则解析、状态映射与字段容错；任何接口
/// 字段都按「缺省可降级」处理，但结构缺失仍交给 API 层报协议错误。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

/// 把接口里的数字或数字字符串解析成整数，无法识别时返回 `null`。
int? venueJsonInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

/// 把接口字段转成去掉首尾空白的文本，`null` 转为空字符串。
String venueJsonText(Object? value) => value == null ? '' : '$value'.trim();

/// 把接口字段转成字符串键 Map，兼容平台把嵌套对象序列化成 JSON 文本的情况。
Map<String, dynamic>? venueJsonMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  if (value is String) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } on FormatException {
      return null;
    }
  }
  return null;
}

/// 把接口字段转成列表，缺省或类型不符时返回空列表。
List<dynamic> venueJsonList(Object? value) => value is List ? value : const [];

/// 并行等待两个 Future，并把 [ParallelWaitError] 还原为原始异常与堆栈。
Future<(T1, T2)> venueWait2<T1, T2>(Future<T1> first, Future<T2> second) async {
  try {
    return await (first, second).wait;
  } on ParallelWaitError<(T1?, T2?), (AsyncError?, AsyncError?)> catch (error) {
    final failure = error.errors.$1 ?? error.errors.$2;
    if (failure == null) rethrow;
    Error.throwWithStackTrace(failure.error, failure.stackTrace);
  }
}

/// 并行等待三个 Future，并把 [ParallelWaitError] 还原为原始异常与堆栈。
Future<(T1, T2, T3)> venueWait3<T1, T2, T3>(
  Future<T1> first,
  Future<T2> second,
  Future<T3> third,
) async {
  try {
    return await (first, second, third).wait;
  } on ParallelWaitError<
    (T1?, T2?, T3?),
    (AsyncError?, AsyncError?, AsyncError?)
  > catch (error) {
    final failure = error.errors.$1 ?? error.errors.$2 ?? error.errors.$3;
    if (failure == null) rethrow;
    Error.throwWithStackTrace(failure.error, failure.stackTrace);
  }
}

String _trimSeconds(String time) {
  final match = RegExp(r'^(\d{1,2}:\d{2})(?::\d{2})?').firstMatch(time.trim());
  return match?.group(1) ?? time.trim();
}

/// 把平台返回的开放时间范围（如 `08:30:00-21:30:00`）格式化为 `08:30–21:30`。
String venueTimeRangeLabel(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return '';
  final parts = text.split('-');
  if (parts.length != 2) return text;
  final start = _trimSeconds(parts[0]);
  final end = _trimSeconds(parts[1]);
  if (start.isEmpty || end.isEmpty) return text;
  return '$start–$end';
}

DateTime? _parseDateOnly(String raw) {
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw.trim());
  if (match == null) return null;
  final year = int.tryParse(match.group(1)!);
  final month = int.tryParse(match.group(2)!);
  final day = int.tryParse(match.group(3)!);
  if (year == null || month == null || day == null) return null;
  final date = DateTime(year, month, day);
  if (date.month != month || date.day != day) return null;
  return date;
}

/// 把 `YYYY-MM-DD` 格式化为「M月d日」；解析失败时原样返回。
String venueDateTitle(String raw) {
  final date = _parseDateOnly(raw);
  if (date == null) return raw;
  return '${date.month}月${date.day}日';
}

/// 日期对应的星期简称（周一至周日）；解析失败时返回空字符串。
String venueWeekday(String raw) {
  final date = _parseDateOnly(raw);
  if (date == null) return '';
  const names = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  return names[date.weekday - 1];
}

/// 把场馆公告、管理规定等 HTML 片段转成便于阅读的纯文本。
String htmlToPlainText(String html) {
  if (html.isEmpty) return '';
  var text = html
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(
        RegExp(
          r'</(?:p|div|li|tr|h[1-6]|section|article|blockquote)\s*>',
          caseSensitive: false,
        ),
        '\n',
      )
      .replaceAll(RegExp(r'<li\b[^>]*>', caseSensitive: false), '• ')
      .replaceAll(RegExp(r'<[^>]+>'), '');
  text = text.replaceAllMapped(RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'), (
    match,
  ) {
    final entity = match.group(1)!;
    switch (entity.toLowerCase()) {
      case 'nbsp':
        return ' ';
      case 'amp':
        return '&';
      case 'lt':
        return '<';
      case 'gt':
        return '>';
      case 'quot':
        return '"';
      case 'apos':
        return "'";
    }
    if (entity.startsWith('#x') || entity.startsWith('#X')) {
      final code = int.tryParse(entity.substring(2), radix: 16);
      return code == null ? match.group(0)! : String.fromCharCode(code);
    }
    if (entity.startsWith('#')) {
      final code = int.tryParse(entity.substring(1));
      return code == null ? match.group(0)! : String.fromCharCode(code);
    }
    return match.group(0)!;
  });
  final lines = text
      .split(RegExp(r'\r?\n'))
      .map((line) => line.replaceAll(RegExp(r'[ \t\u00a0]+'), ' ').trim())
      .where((line) => line.isNotEmpty);
  return lines.join('\n');
}

/// 场馆列表项（`event/list`）。
class VenueSummary {
  const VenueSummary({
    required this.id,
    required this.name,
    required this.eventCode,
    required this.bookWay,
  });

  /// 从接口 JSON 解析场馆摘要。
  factory VenueSummary.fromJson(Map<String, dynamic> json) {
    final type = venueJsonMap(json['type']);
    return VenueSummary(
      id: venueJsonText(json['id']),
      name: venueJsonText(json['name']),
      eventCode: venueJsonInt(type?['code']),
      bookWay: venueJsonInt(type?['bookWay']),
    );
  }

  final String id;
  final String name;

  /// 事件类型编码；体育场馆为 1，班车模板为 2。
  final int? eventCode;

  /// 预约方式；体育场馆为 2，会议室 / 班车模板为 1。
  final int? bookWay;

  /// 是否属于可在本小程序预约的体育场馆。
  bool get isVenue => eventCode == 1 && bookWay == 2;

  /// 是否位于金牛湖园区。
  bool get isJinlingLake => name.contains('金牛湖');
}

/// 场馆公告（来自事件详情 `extAttr.partList`）。
class VenueAnnouncement {
  const VenueAnnouncement({required this.title, required this.content});

  /// 从接口 JSON 解析公告，过滤空标题与空正文。
  static VenueAnnouncement? tryParse(Object? raw) {
    final json = venueJsonMap(raw);
    if (json == null) return null;
    final title = venueJsonText(json['name']);
    final content = htmlToPlainText(venueJsonText(json['content']));
    if (title.isEmpty || content.isEmpty) return null;
    return VenueAnnouncement(title: title, content: content);
  }

  final String title;
  final String content;
}

/// 场馆预约活动详情（`event/detail`）。
class VenueEventDetail {
  const VenueEventDetail({
    required this.name,
    required this.brief,
    required this.contentText,
    required this.needApproval,
    required this.needForm,
    required this.announcements,
  });

  /// 从接口 JSON 解析活动详情，保留公告与纯文本管理规定。
  factory VenueEventDetail.fromJson(Map<String, dynamic> json) {
    final extAttr = venueJsonMap(json['extAttr']);
    final announcements = <VenueAnnouncement>[
      for (final item in venueJsonList(extAttr?['partList']))
        ?VenueAnnouncement.tryParse(item),
    ];
    return VenueEventDetail(
      name: venueJsonText(json['name']),
      brief: venueJsonText(json['brief']),
      contentText: htmlToPlainText(venueJsonText(json['content'])),
      needApproval: venueJsonInt(json['needApproval']) ?? 0,
      needForm: venueJsonInt(json['needForm']) ?? 0,
      announcements: List.unmodifiable(announcements),
    );
  }

  final String name;
  final String brief;
  final String contentText;
  final int needApproval;
  final int needForm;
  final List<VenueAnnouncement> announcements;
}

/// 场馆预约规则，由 `rule/instances/list` 的限次与开放时间规则合并而来。
class VenueRules {
  const VenueRules({
    this.maxSlotsOnce,
    this.isContinuousSlot = false,
    this.openStartTime = '',
    this.openEndTime = '',
    this.openStartType = 0,
  });

  /// 按前端同款字段匹配解析限次规则和每日开放时间规则。
  ///
  /// 只有同时满足 `definitionCode` 与 `itemCode` 的条目才生效，不能只看
  /// 规则名称，平台里存在共用同一 `definitionCode` 的不同条目。
  factory VenueRules.parse({
    required List<dynamic> limitRules,
    required List<dynamic> openRules,
  }) {
    int? oneRes;
    int? once;
    var continuous = false;
    for (final raw in limitRules) {
      final item = venueJsonMap(raw);
      if (item == null) continue;
      final definition = venueJsonText(item['definitionCode']);
      final itemCode = venueJsonText(item['itemCode']);
      final formData =
          venueJsonMap(item['formData']) ?? const <String, dynamic>{};
      if (definition == 'oneResBookSlotsLimit') {
        oneRes = itemCode == 'limit_res_slots'
            ? venueJsonInt(formData['oneResBookSlots'])
            : null;
      }
      if (definition == 'onceBookSlotsLimit') {
        once = itemCode == 'limit_once_slots'
            ? venueJsonInt(formData['onceBookSlots'])
            : null;
      }
      if (definition == 'isContinuousSlot') {
        continuous = itemCode == 'limit_continuous';
      }
    }
    var openStart = '';
    var openEnd = '';
    var openType = 0;
    for (final raw in openRules) {
      final item = venueJsonMap(raw);
      if (item == null) continue;
      if (venueJsonText(item['definitionCode']) != 'openTimeEveryDay') continue;
      if (venueJsonText(item['itemCode']) != 'day_open') continue;
      final formData = venueJsonMap(item['formData']);
      if (formData == null) continue;
      openStart = venueJsonText(formData['startTime']);
      openEnd = venueJsonText(formData['endTime']);
      openType = venueJsonInt(formData['type']) ?? 0;
    }
    final maxSlotsOnce = oneRes == null
        ? once
        : once == null
        ? oneRes
        : math.min(oneRes, once);
    return VenueRules(
      maxSlotsOnce: maxSlotsOnce,
      isContinuousSlot: continuous,
      openStartTime: openStart,
      openEndTime: openEnd,
      openStartType: openType,
    );
  }

  /// 单次最多可选时段数；`null` 表示不限制。
  final int? maxSlotsOnce;

  /// 所选时段是否必须连续。
  final bool isContinuousSlot;

  /// 每日开放起始时间（HH:mm）。
  final String openStartTime;

  /// 每日开放结束时间（HH:mm）。
  final String openEndTime;

  /// 结束时间类型：1 表示结束时间在次日。
  final int openStartType;

  /// 是否存在有效的每日开放时间窗口。
  bool get hasDailyOpenWindow =>
      openStartTime.isNotEmpty && openEndTime.isNotEmpty;

  /// 在 [now] 时刻是否处于每日开放预约时段内。
  ///
  /// 与平台前端保持一致：必须严格满足 `开始:00 < 当前时刻 < 结束:00`；
  /// 结束时间在次日（`openStartType == 1` 且结束时刻不晚于开始时刻）时，
  /// 跨午夜的凌晨时段也视为开放。规则缺失或格式无法识别时按不限制处理。
  bool isOpenAt(DateTime now) {
    if (!hasDailyOpenWindow) return true;
    final start = _secondsOfDay(openStartTime);
    final end = _secondsOfDay(openEndTime);
    if (start == null || end == null) return true;
    final current = now.hour * 3600 + now.minute * 60 + now.second;
    if (openStartType == 1 && end <= start) {
      final shifted = current < start ? current + 86400 : current;
      return start < shifted && shifted < end + 86400;
    }
    return start < current && current < end;
  }

  /// 不在开放时段内时返回提示文案，否则返回 `null`。
  String? closedNoticeAt(DateTime now) {
    if (!hasDailyOpenWindow || isOpenAt(now)) return null;
    final nextDay = openStartType == 1 ? '次日 ' : '';
    return '预约每日开放时间为 $openStartTime 至 $nextDay$openEndTime';
  }

  static int? _secondsOfDay(String raw) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(raw.trim());
    if (match == null) return null;
    final hour = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2)!);
    if (hour == null || minute == null) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    return hour * 3600 + minute * 60;
  }
}

/// 某个日期对该场地的可约状态（`date/visible/status/search`）。
class VenueDateStatus {
  const VenueDateStatus({required this.date, required this.status});

  /// 从接口 JSON 解析日期状态。
  factory VenueDateStatus.fromJson(Map<String, dynamic> json) {
    return VenueDateStatus(
      date: venueJsonText(json['date']),
      status: venueJsonInt(json['status']) ?? 0,
    );
  }

  final String date;

  /// 0 可约、1 可能已满、2 已过期。
  final int status;

  /// 日期标签上的状态文案。
  String get label => switch (status) {
    0 => '可约',
    1 => '可能已满',
    2 => '已过期',
    _ => '',
  };
}

/// 场地摘要（`resource/list`）。
class VenueResource {
  const VenueResource({
    required this.id,
    required this.name,
    required this.address,
  });

  /// 从接口 JSON 解析场地。
  factory VenueResource.fromJson(Map<String, dynamic> json) {
    return VenueResource(
      id: venueJsonText(json['id']),
      name: venueJsonText(json['name']),
      address: venueJsonText(json['address']),
    );
  }

  final String id;
  final String name;
  final String address;
}

/// 某天的场地列表与开放时间范围。
class VenueResourcePage {
  const VenueResourcePage({required this.minAndMax, required this.resources});

  final String minAndMax;
  final List<VenueResource> resources;
}

/// 场地详情（`resource/detail`），只保留展示所需的非个人字段。
class VenueResourceDetail {
  const VenueResourceDetail({
    required this.id,
    required this.name,
    required this.address,
    required this.capacity,
    required this.description,
    required this.detail,
  });

  /// 从接口 JSON 解析场地详情，忽略联系人等个人字段。
  factory VenueResourceDetail.fromJson(Map<String, dynamic> json) {
    return VenueResourceDetail(
      id: venueJsonText(json['id']),
      name: venueJsonText(json['name']),
      address: venueJsonText(json['address']),
      capacity: venueJsonInt(json['capacity']),
      description: htmlToPlainText(venueJsonText(json['description'])),
      detail: htmlToPlainText(venueJsonText(json['detail'])),
    );
  }

  final String id;
  final String name;
  final String address;
  final int? capacity;
  final String description;
  final String detail;
}

/// 时段状态文案：0 可约、1 已约满、2 过期、3 预留，负数为不可约原因。
String venueSlotStatusText(int status, {String reason = ''}) {
  switch (status) {
    case 0:
      return '可约';
    case 1:
      return '已约满';
    case 2:
      return '过期';
    case 3:
      return '预留';
    case -1:
      final text = reason.trim();
      return text.isEmpty ? '不可约' : text;
    case -2:
      return '不可约';
    case -3:
      return '无预约';
    default:
      return '不可约';
  }
}

/// 单个可预约时段。
class VenueSlot {
  const VenueSlot({
    required this.slotId,
    required this.scheduleId,
    required this.slotOrder,
    required this.slotName,
    required this.startTime,
    required this.endTime,
    required this.capacity,
    required this.bookedNums,
    required this.status,
    required this.reason,
    required this.price,
  });

  /// 从接口 JSON 解析时段；`resource/list` 与 `date/slot/searchByRes` 同构。
  factory VenueSlot.fromJson(
    Map<String, dynamic> json, {
    int fallbackOrder = 0,
  }) {
    return VenueSlot(
      slotId: venueJsonText(json['slotId']),
      scheduleId: venueJsonText(json['scheduleId']),
      slotOrder: venueJsonInt(json['slotOrder']) ?? fallbackOrder,
      slotName: venueJsonText(json['slotName']),
      startTime: venueJsonText(json['startTime']),
      endTime: venueJsonText(json['endTime']),
      capacity: venueJsonInt(json['capacity']) ?? 0,
      bookedNums: venueJsonInt(json['bookedNums']) ?? 0,
      status: venueJsonInt(json['status']) ?? -2,
      reason: venueJsonText(json['reason']),
      price: json['price'] is num ? (json['price'] as num).toDouble() : null,
    );
  }

  final String slotId;
  final String scheduleId;
  final int slotOrder;
  final String slotName;
  final String startTime;
  final String endTime;
  final int capacity;
  final int bookedNums;
  final int status;
  final String reason;
  final double? price;

  /// 提交给平台使用的时段区间，保持接口原始时间格式。
  String get bookSlot => '$startTime-$endTime';

  /// 展示用起止时间，去掉秒，如 `08:00-09:00`。
  String get displayRange =>
      '${_trimSeconds(startTime)}-${_trimSeconds(endTime)}';

  /// 格子主标题：优先平台给的 `slotName`，否则显示起止时间。
  String get label => slotName.isNotEmpty ? slotName : displayRange;

  /// 选择态使用的稳定键；缺少 `slotId` 时退回场次与序号组合。
  String get selectionKey =>
      slotId.isNotEmpty ? slotId : '${scheduleId}_${slotOrder}_$startTime';

  /// 当前剩余名额，不会小于 0。
  int get remaining => math.max(0, capacity - bookedNums);

  /// 是否只按状态 0 可点选。
  bool get isSelectable => status == 0;

  /// 状态文案。
  String get statusText => venueSlotStatusText(status, reason: reason);

  /// 是否需要付费（价格为正数时展示）。
  bool get isPaid => (price ?? 0) > 0;
}

/// 我的预约列表项（`mine/list`）。
class VenueMineRecord {
  const VenueMineRecord({
    required this.id,
    required this.eventId,
    required this.eventName,
    required this.resourceNames,
    required this.bookDates,
    required this.bookDateSlots,
    required this.status,
    required this.bookStatus,
    required this.statusDesc,
    required this.createTime,
  });

  /// 从接口 JSON 解析我的预约条目，列表与详情 `mine` 共用。
  factory VenueMineRecord.fromJson(Map<String, dynamic> json) {
    final status = venueJsonInt(json['status']);
    final bookStatus = venueJsonInt(json['bookStatus']);
    final desc = venueJsonText(json['statusDesc']);
    return VenueMineRecord(
      id: venueJsonText(json['id']),
      eventId: venueJsonText(json['eventId']),
      eventName: venueJsonText(json['eventName']),
      resourceNames: _joinText(json['resourceNames']),
      bookDates: _joinText(json['bookDates']),
      bookDateSlots: _joinSlotRanges(json['bookDateSlots']),
      status: status,
      bookStatus: bookStatus,
      statusDesc: desc.isNotEmpty ? desc : _statusDescOf(bookStatus ?? status),
      createTime: _normalizeDateTime(venueJsonText(json['createTime'])),
    );
  }

  final String id;
  final String eventId;
  final String eventName;
  final String resourceNames;
  final String bookDates;
  final String bookDateSlots;
  final int? status;
  final int? bookStatus;
  final String statusDesc;
  final String createTime;

  /// 是否处于可取消状态（待使用 / 审批中 / 待支付等业务状态）。
  bool get canCancel =>
      venueBookingCancellableStatuses.contains(bookStatus ?? status);
}

/// 可取消预约的业务状态集合（前端「取消」按钮的显示条件）。
const Set<int> venueBookingCancellableStatuses = {1, 2, 3, 6, 11};

/// 我的预约分页结果。
class VenueMinePage {
  const VenueMinePage({required this.total, required this.items});

  final int total;
  final List<VenueMineRecord> items;

  /// 是否还有下一页。
  bool get hasMore => items.length < total;
}

/// 单个时段明细（`mine/detail` 的 `slotRecords`）。
class VenueSlotRecord {
  const VenueSlotRecord({
    required this.id,
    required this.bookSlot,
    required this.seatName,
    required this.areaName,
    required this.bookNum,
    required this.isCancelStatus,
    required this.isUsed,
  });

  /// 从接口 JSON 解析时段明细。
  factory VenueSlotRecord.fromJson(Map<String, dynamic> json) {
    return VenueSlotRecord(
      id: venueJsonText(json['id']),
      bookSlot: venueJsonText(json['bookSlot']),
      seatName: venueJsonText(json['seatName']),
      areaName: venueJsonText(json['areaName']),
      bookNum: venueJsonInt(json['bookNum']),
      isCancelStatus: venueJsonInt(json['isCancelStatus']) ?? 0,
      isUsed: venueJsonInt(json['isUsed']) ?? 0,
    );
  }

  final String id;
  final String bookSlot;
  final String seatName;
  final String areaName;
  final int? bookNum;
  final int isCancelStatus;
  final int isUsed;

  /// 展示用时段，规范成 `HH:mm-HH:mm`。
  String get displayRange => venueSlotRangeLabel(bookSlot);

  /// 是否已取消。
  bool get isCancelled => isCancelStatus == 1;

  /// 是否可被勾选取消：未取消且未使用。
  bool get isCancellable => !isCancelled && isUsed == 0;
}

/// `mine/detail` 里的日期明细。
class VenueDateRecord {
  const VenueDateRecord({required this.bookDate, required this.slotRecords});

  /// 从接口 JSON 解析日期明细。
  factory VenueDateRecord.fromJson(Map<String, dynamic> json) {
    return VenueDateRecord(
      bookDate: venueJsonText(json['bookDate']),
      slotRecords: [
        for (final raw in venueJsonList(json['slotRecords']))
          if (venueJsonMap(raw) case final slot?)
            VenueSlotRecord.fromJson(slot),
      ],
    );
  }

  final String bookDate;
  final List<VenueSlotRecord> slotRecords;
}

/// `mine/detail` 里的场地明细。
class VenueResourceRecord {
  const VenueResourceRecord({
    required this.resourceName,
    required this.dateRecords,
  });

  /// 从接口 JSON 解析场地明细；联系人等个人字段不进入模型。
  factory VenueResourceRecord.fromJson(Map<String, dynamic> json) {
    return VenueResourceRecord(
      resourceName: venueJsonText(json['resourceName']),
      dateRecords: [
        for (final raw in venueJsonList(json['dateRecords']))
          if (venueJsonMap(raw) case final date?)
            VenueDateRecord.fromJson(date),
      ],
    );
  }

  final String resourceName;
  final List<VenueDateRecord> dateRecords;
}

/// 我的预约详情（`mine/detail`）。
class VenueMineDetail {
  const VenueMineDetail({required this.mine, required this.records});

  /// 从接口 JSON 解析预约详情；联系人、预约人员等个人字段不进入模型，
  /// 更不会写入日志或落盘。
  factory VenueMineDetail.fromJson(Map<String, dynamic> json) {
    final mine = venueJsonMap(json['mine']);
    return VenueMineDetail(
      mine: VenueMineRecord.fromJson(mine ?? const <String, dynamic>{}),
      records: [
        for (final raw in venueJsonList(json['resRecords']))
          if (venueJsonMap(raw) case final record?)
            VenueResourceRecord.fromJson(record),
      ],
    );
  }

  final VenueMineRecord mine;
  final List<VenueResourceRecord> records;

  /// 整条预约是否允许取消。
  bool get canCancel => mine.canCancel;

  /// 所有未取消且未使用的时段记录 id，用于按选中记录取消。
  List<String> get cancellableSlotIds => [
    for (final record in records)
      for (final date in record.dateRecords)
        for (final slot in date.slotRecords)
          if (slot.isCancellable && slot.id.isNotEmpty) slot.id,
  ];

  /// 当前预约总时段数（不含已取消）。
  int get activeSlotCount {
    var count = 0;
    for (final record in records) {
      for (final date in record.dateRecords) {
        for (final slot in date.slotRecords) {
          if (!slot.isCancelled) count++;
        }
      }
    }
    return count;
  }
}

String _joinText(Object? raw) {
  if (raw is List) {
    return raw
        .map((item) => item == null ? '' : venueJsonText(item))
        .where((item) => item.isNotEmpty)
        .join('、');
  }
  return venueJsonText(raw);
}

String _joinSlotRanges(Object? raw) {
  if (raw is List) {
    return raw
        .map((item) {
          if (item is Map) {
            final map = Map<String, dynamic>.from(item);
            final slot = venueJsonText(map['bookSlot']);
            if (slot.isNotEmpty) return venueSlotRangeLabel(slot);
            return venueSlotRangeLabel(
              '${venueJsonText(map['startTime'])}-${venueJsonText(map['endTime'])}',
            );
          }
          return venueSlotRangeLabel(venueJsonText(item));
        })
        .where((item) => item.isNotEmpty)
        .join('、');
  }
  return venueSlotRangeLabel(venueJsonText(raw));
}

/// 把任意时段文案规范成 `HH:mm-HH:mm`；无法识别时原样返回。
///
/// 直接在全文中匹配时间区间，兼容带日期前缀、秒以及 `~`/`至` 分隔符的写法，
/// 也避免把 `08:00 - 09:00` 这类带空格的时间误当成日期前缀截断。
String venueSlotRangeLabel(String raw) {
  final text = raw.trim();
  final match = RegExp(r'(\d{1,2}:\d{2})(?::\d{2})?\s*[-~至]\s*(\d{1,2}:\d{2})')
      .firstMatch(text);
  if (match != null) return '${match.group(1)}-${match.group(2)}';
  return text;
}

String _normalizeDateTime(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return '';
  final match = RegExp(r'^(\d{4}-\d{2}-\d{2})[ T](\d{2}:\d{2})(?::(\d{2}))?')
      .firstMatch(text);
  if (match == null) return text;
  return '${match.group(1)} ${match.group(2)}:${match.group(3) ?? '00'}';
}

String _statusDescOf(int? status) => switch (status) {
  6 => '待使用',
  2 => '审批中',
  3 => '待支付',
  4 => '已取消',
  5 => '已关闭',
  10 => '已完成',
  -1 => '预约失败',
  _ => '',
};
