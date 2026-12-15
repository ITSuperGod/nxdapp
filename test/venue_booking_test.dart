import 'dart:async';
import 'dart:convert';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xingli/core/auth/campus_transport.dart';
import 'package:xingli/core/auth/cas_session.dart';
import 'package:xingli/core/auth/portal_cookie_store.dart';
import 'package:xingli/core/auth/portal_exceptions.dart';
import 'package:xingli/core/auth/portal_session.dart';
import 'package:xingli/core/auth/service_auth_spec.dart';
import 'package:xingli/core/auth/session_executor.dart';
import 'package:xingli/core/config/campus_config.dart';
import 'package:xingli/core/logging/diagnostic_error.dart';
import 'package:xingli/core/theme.dart';
import 'package:xingli/mini_apps/venue_booking/venue_booking_api.dart';
import 'package:xingli/mini_apps/venue_booking/venue_booking_controller.dart';
import 'package:xingli/mini_apps/venue_booking/venue_booking_detail_page.dart';
import 'package:xingli/mini_apps/venue_booking/venue_booking_mine_detail_page.dart';
import 'package:xingli/mini_apps/venue_booking/venue_booking_models.dart';
import 'package:xingli/mini_apps/venue_booking/venue_booking_page.dart';

// ==================== 测试夹具（全部为脱敏合成数据） ====================

VenueSummary _venue(String id, String name) =>
    VenueSummary(id: id, name: name, eventCode: 1, bookWay: 2);

VenueEventDetail _eventDetail({
  String name = '测试体育馆',
  String brief = '测试场馆说明',
  String content = '',
  int needApproval = 0,
  int needForm = 0,
  List<VenueAnnouncement> announcements = const [],
}) => VenueEventDetail(
  name: name,
  brief: brief,
  contentText: content,
  needApproval: needApproval,
  needForm: needForm,
  announcements: announcements,
);

VenueResource _resource(String id, String name, {String address = ''}) =>
    VenueResource(id: id, name: name, address: address);

VenueSlot _slot(
  int order, {
  String? id,
  String start = '08:00:00',
  String end = '09:00:00',
  int status = 0,
  String reason = '',
  String slotName = '',
  int capacity = 4,
  int bookedNums = 0,
  double? price,
  String scheduleId = 'schedule-1',
}) => VenueSlot(
  slotId: id ?? 'slot-$order',
  scheduleId: scheduleId,
  slotOrder: order,
  slotName: slotName,
  startTime: start,
  endTime: end,
  capacity: capacity,
  bookedNums: bookedNums,
  status: status,
  reason: reason,
  price: price,
);

VenueMineRecord _mineRecord({
  String id = 'mine-1',
  String eventName = '测试体育馆',
  String resourceNames = '1号场',
  String bookDates = '2026-12-14',
  String bookDateSlots = '08:00-09:00、09:00-10:00',
  int status = 6,
  int? bookStatus = 6,
  String statusDesc = '待使用',
  String createTime = '2026-12-13 20:00:00',
}) => VenueMineRecord(
  id: id,
  eventId: 'venue-1',
  eventName: eventName,
  resourceNames: resourceNames,
  bookDates: bookDates,
  bookDateSlots: bookDateSlots,
  status: status,
  bookStatus: bookStatus,
  statusDesc: statusDesc,
  createTime: createTime,
);

VenueSlotRecord _slotRecord(
  String id,
  String bookSlot, {
  int isCancelStatus = 0,
  int isUsed = 0,
  String seatName = '',
  String areaName = '',
  int? bookNum = 1,
}) => VenueSlotRecord(
  id: id,
  bookSlot: bookSlot,
  seatName: seatName,
  areaName: areaName,
  bookNum: bookNum,
  isCancelStatus: isCancelStatus,
  isUsed: isUsed,
);

VenueMineDetail _mineDetail({
  VenueMineRecord? mine,
  List<VenueResourceRecord>? records,
}) => VenueMineDetail(
  mine: mine ?? _mineRecord(),
  records:
      records ??
      [
        VenueResourceRecord(
          resourceName: '1号场',
          dateRecords: [
            VenueDateRecord(
              bookDate: '2026-12-14',
              slotRecords: [
                _slotRecord('slot-1', '08:00:00-09:00:00'),
                _slotRecord('slot-2', '09:00:00-10:00:00'),
              ],
            ),
          ],
        ),
      ],
);

class _FakeGateway implements VenueBookingGateway {
  _FakeGateway({
    this.bound = true,
    List<VenueSummary>? venues,
    VenueEventDetail? detail,
    List<String>? dates,
    VenueRules? rules,
    Map<String, VenueResourcePage>? resourcePages,
    Map<String, List<VenueSlot>>? slotsByKey,
    List<VenueDateStatus>? statuses,
    VenueResourceDetail? resourceDetail,
    Map<int, VenueMinePage>? minePages,
    this.mineDetail,
  }) : venues = venues ?? const [],
       detail = detail ?? _eventDetail(),
       dates = dates ?? const ['2026-12-14'],
       rulesValue = rules ?? const VenueRules(),
       resourcePages = resourcePages ?? const {},
       slotsByKey = slotsByKey ?? const {},
       statuses = statuses ?? const [],
       resourceDetailValue = resourceDetail,
       minePages = minePages ?? const {};

  bool bound;
  List<VenueSummary> venues;
  VenueEventDetail detail;
  List<String> dates;
  VenueRules rulesValue;
  Map<String, VenueResourcePage> resourcePages;
  Map<String, List<VenueSlot>> slotsByKey;
  List<VenueDateStatus> statuses;
  VenueResourceDetail? resourceDetailValue;
  Map<int, VenueMinePage> minePages;
  VenueMineDetail? mineDetail;
  Future<void> Function(int pageNum)? mineGate;
  Future<void> Function()? listVenuesGate;
  Future<void> Function(int call)? slotsGate;
  Future<void> Function(String resourceId, int call)? resourceDetailGate;
  Future<void> Function()? createGate;

  Object? listVenuesError;
  Object? detailError;
  Object? rulesError;
  Object? resourcesError;
  Object? slotsError;
  Object? resourceDetailError;
  Object? mineError;
  Object? mineDetailError;
  Object? createError;
  Object? cancelError;

  int listVenuesCalls = 0;
  int detailCalls = 0;
  int resourceDetailCalls = 0;
  int slotsCalls = 0;
  final List<int> minePagesRequested = [];
  final List<
    ({
      String eventId,
      String resourceId,
      String resourceName,
      String bookDate,
      List<VenueSlot> slots,
    })
  >
  created = [];
  final List<({String id, List<String>? mineRecordIds})> cancelled = [];

  @override
  Future<bool> isPortalBound() async => bound;

  @override
  Future<List<VenueSummary>> listVenues() async {
    listVenuesCalls++;
    if (listVenuesGate case final gate?) await gate();
    if (listVenuesError case final error?) throw error;
    return venues;
  }

  @override
  Future<VenueEventDetail> eventDetail(String eventId) async {
    detailCalls++;
    if (detailError case final error?) throw error;
    return detail;
  }

  @override
  Future<List<String>> visibleDates(String eventId) async => dates;

  @override
  Future<List<VenueDateStatus>> dateStatuses({
    required String eventId,
    required String resourceId,
  }) async => statuses;

  @override
  Future<VenueResourcePage> resources({
    required String eventId,
    required String bookDate,
  }) async {
    if (resourcesError case final error?) throw error;
    return resourcePages[bookDate] ??
        const VenueResourcePage(minAndMax: '', resources: []);
  }

  @override
  Future<VenueResourceDetail> resourceDetail(String resourceId) async {
    resourceDetailCalls++;
    if (resourceDetailGate case final gate?) {
      await gate(resourceId, resourceDetailCalls);
    }
    if (resourceDetailError case final error?) throw error;
    return resourceDetailValue ??
        VenueResourceDetail(
          id: resourceId,
          name: '场地',
          address: '',
          capacity: null,
          description: '',
          detail: '',
        );
  }

  @override
  Future<List<VenueSlot>> slots({
    required String eventId,
    required String resourceId,
    required String bookDate,
  }) async {
    slotsCalls++;
    if (slotsGate case final gate?) await gate(slotsCalls);
    if (slotsError case final error?) throw error;
    return slotsByKey['$bookDate|$resourceId'] ?? const [];
  }

  @override
  Future<VenueRules> rules(String eventId) async {
    if (rulesError case final error?) throw error;
    return rulesValue;
  }

  @override
  Future<VenueMinePage> myBookings({
    required int pageNum,
    required int pageSize,
    int? bookStatus,
  }) async {
    minePagesRequested.add(pageNum);
    if (mineGate case final gate?) await gate(pageNum);
    if (mineError case final error?) throw error;
    return minePages[pageNum] ?? const VenueMinePage(total: 0, items: []);
  }

  @override
  Future<VenueMineDetail> myBookingDetail(String bookMineId) async {
    if (mineDetailError case final error?) throw error;
    return mineDetail ?? _mineDetail();
  }

  @override
  Future<void> createBooking({
    required String eventId,
    required String resourceId,
    required String resourceName,
    required String bookDate,
    required List<VenueSlot> slots,
  }) async {
    if (createGate case final gate?) await gate();
    if (createError case final error?) throw error;
    created.add((
      eventId: eventId,
      resourceId: resourceId,
      resourceName: resourceName,
      bookDate: bookDate,
      slots: List.of(slots),
    ));
  }

  @override
  Future<void> cancelBooking({
    required String id,
    List<String>? mineRecordIds,
  }) async {
    if (cancelError case final error?) throw error;
    cancelled.add((
      id: id,
      mineRecordIds: mineRecordIds == null ? null : List.of(mineRecordIds),
    ));
  }
}

class _MemoryStorage implements Storage {
  final values = <String, String>{};

  @override
  Future<void> init(bool persistSession, bool ignoreExpires) async {}

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }

  @override
  Future<void> deleteAll(List<String> keys) async {
    keys.forEach(values.remove);
  }
}

class _MeetingHarness {
  _MeetingHarness(this.respond, {this.landingStatus = 200}) {
    dio.httpClientAdapter = _Adapter(this);
    final transport = CampusTransport.authenticated(
      dio: dio,
      cookieStore: cookies,
    );
    executor = SessionExecutor(
      transport: transport,
      cookieStore: cookies,
      authenticate: (service, {bool forceFreshLogin = false}) async {
        logins++;
        return CasAuthenticationResult(
          landingUri: Uri.parse('${PortalServices.meeting}mock-landing'),
        );
      },
    );
  }

  final ResponseBody Function(RequestOptions options) respond;
  final int landingStatus;
  final cookies = PortalCookieStore(storage: _MemoryStorage());
  final dio = Dio();
  late final SessionExecutor executor;
  final requests = <RequestOptions>[];
  int logins = 0;

  ResponseBody handle(RequestOptions options) {
    final landingPath = '${Uri.parse(PortalServices.meeting).path}mock-landing';
    if (options.method == 'GET' && options.uri.path == landingPath) {
      return ResponseBody.fromString(
        landingStatus >= 400
            ? '<html><head><title>403 Forbidden</title></head><body>403 Forbidden</body></html>'
            : '<html><body>场馆预约</body></html>',
        landingStatus,
        headers: {
          Headers.contentTypeHeader: ['text/html'],
        },
      );
    }
    requests.add(options);
    return respond(options);
  }
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.harness);

  final _MeetingHarness harness;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => harness.handle(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Object value, {int status = 200}) =>
    ResponseBody.fromString(
      jsonEncode(value),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );

ResponseBody _textResponse(String value, {int status = 200}) =>
    ResponseBody.fromString(
      value,
      status,
      headers: {
        Headers.contentTypeHeader: ['text/plain'],
      },
    );

Map<String, dynamic> _requestBody(RequestOptions options) {
  final data = options.data;
  if (data is Map) return Map<String, dynamic>.from(data);
  if (data is String) {
    final decoded = jsonDecode(data);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  }
  throw StateError('请求体不是 JSON 对象');
}

class _Launcher extends StatelessWidget {
  const _Launcher({
    required this.label,
    required this.builder,
    required this.onResult,
  });

  final String label;
  final WidgetBuilder builder;
  final ValueChanged<bool?> onResult;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () async {
            final result = await Navigator.of(context)
                .push<bool>(MaterialPageRoute<bool>(builder: builder));
            onResult(result);
          },
          child: Text(label),
        ),
      ),
    );
  }
}

Future<void> _pumpHost(
  WidgetTester tester, {
  required String label,
  required WidgetBuilder builder,
  required ValueChanged<bool?> onResult,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(430, 1600);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    MaterialApp(
      theme: appLightTheme(),
      home: _Launcher(label: label, builder: builder, onResult: onResult),
    ),
  );
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Future<void> _pumpPage(
  WidgetTester tester,
  Widget home, {
  Size size = const Size(430, 1600),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(MaterialApp(theme: appLightTheme(), home: home));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    VenueBookingApi.debugExecutor = null;
  });

  group('场馆预约模型与规则', () {
    test('限次规则按 definitionCode 与 itemCode 严格匹配并取较小上限', () {
      final rules = VenueRules.parse(
        limitRules: [
          {
            'definitionCode': 'oneResBookSlotsLimit',
            'itemCode': 'limit_res_slots',
            'formData': {'oneResBookSlots': 3},
          },
          {
            'definitionCode': 'onceBookSlotsLimit',
            'itemCode': 'limit_once_slots',
            'formData': {'onceBookSlots': 2},
          },
          {
            'definitionCode': 'onceBookNumsLimit',
            'itemCode': 'limit_once_nums',
            'formData': {'onceNums': 4},
          },
          {
            'definitionCode': 'isContinuousSlot',
            'itemCode': 'no_limit_continuous',
          },
        ],
        openRules: [
          {
            'definitionCode': 'openTimeEveryDay',
            'itemCode': 'day_open',
            'formData': {'startTime': '07:30', 'endTime': '23:00', 'type': 0},
          },
        ],
      );

      expect(rules.maxSlotsOnce, 2);
      expect(rules.isContinuousSlot, isFalse);
      expect(rules.hasDailyOpenWindow, isTrue);
      expect(rules.openStartTime, '07:30');
      expect(rules.openEndTime, '23:00');
      expect(rules.openStartType, 0);
      expect(rules.closedNoticeAt(DateTime(2026, 12, 14, 12)), isNull);
    });

    test('只有标记 limit_continuous 才要求连续时段，限次条目按匹配结果生效', () {
      final continuous = VenueRules.parse(
        limitRules: [
          {
            'definitionCode': 'isContinuousSlot',
            'itemCode': 'limit_continuous',
          },
          {
            'definitionCode': 'onceBookNumsLimit',
            'itemCode': 'no_limit_once_nums',
          },
          {
            'definitionCode': 'oneResBookSlotsLimit',
            'itemCode': 'other_item',
            'formData': {'oneResBookSlots': 9},
          },
        ],
        openRules: const [],
      );
      expect(continuous.isContinuousSlot, isTrue);
      expect(continuous.maxSlotsOnce, isNull);
      expect(continuous.hasDailyOpenWindow, isFalse);

      final single = VenueRules.parse(
        limitRules: [
          {
            'definitionCode': 'onceBookNumsLimit',
            'itemCode': 'limit_once_nums',
            'formData': {'onceNums': 1},
          },
          {
            'definitionCode': 'oneResBookSlotsLimit',
            'itemCode': 'limit_res_slots',
            'formData': {'oneResBookSlots': 1},
          },
        ],
        openRules: const [],
      );
      expect(single.maxSlotsOnce, 1);
    });

    test('每日开放时间严格排除开始与结束时刻，并支持次日文案', () {
      const rules = VenueRules(
        openStartTime: '07:30',
        openEndTime: '23:00',
        openStartType: 1,
      );
      expect(rules.isOpenAt(DateTime(2026, 12, 14, 7, 29, 59)), isFalse);
      expect(rules.isOpenAt(DateTime(2026, 12, 14, 7, 30, 0)), isFalse);
      expect(rules.isOpenAt(DateTime(2026, 12, 14, 7, 30, 1)), isTrue);
      expect(rules.isOpenAt(DateTime(2026, 12, 14, 22, 59, 59)), isTrue);
      expect(rules.isOpenAt(DateTime(2026, 12, 14, 23, 0, 0)), isFalse);
      expect(rules.isOpenAt(DateTime(2026, 12, 14, 23, 0, 1)), isFalse);
      expect(
        rules.closedNoticeAt(DateTime(2026, 12, 14, 7, 30)),
        '预约每日开放时间为 07:30 至 次日 23:00',
      );
      expect(rules.closedNoticeAt(DateTime(2026, 12, 14, 7, 30, 1)), isNull);

      const broken = VenueRules(openStartTime: '不会出现', openEndTime: '23:00');
      expect(broken.isOpenAt(DateTime(2026, 12, 14, 1)), isTrue);
      expect(broken.closedNoticeAt(DateTime(2026, 12, 14, 1)), isNull);

      // 结束时间在次日且早于开始时间时，跨午夜的凌晨时段同样开放。
      const overnight = VenueRules(
        openStartTime: '22:00',
        openEndTime: '02:00',
        openStartType: 1,
      );
      expect(overnight.isOpenAt(DateTime(2026, 12, 14, 22, 0)), isFalse);
      expect(overnight.isOpenAt(DateTime(2026, 12, 14, 23, 30)), isTrue);
      expect(overnight.isOpenAt(DateTime(2026, 12, 14, 1, 30)), isTrue);
      expect(overnight.isOpenAt(DateTime(2026, 12, 14, 2, 0)), isFalse);
      expect(overnight.isOpenAt(DateTime(2026, 12, 14, 12, 0)), isFalse);
      expect(
        overnight.closedNoticeAt(DateTime(2026, 12, 14, 12, 0)),
        '预约每日开放时间为 22:00 至 次日 02:00',
      );
    });

    test('时段状态文案与 VenueSlot 字段派生', () {
      expect(venueSlotStatusText(0), '可约');
      expect(venueSlotStatusText(1), '已约满');
      expect(venueSlotStatusText(2), '过期');
      expect(venueSlotStatusText(3), '预留');
      expect(venueSlotStatusText(-1, reason: '维修'), '维修');
      expect(venueSlotStatusText(-1), '不可约');
      expect(venueSlotStatusText(-2), '不可约');
      expect(venueSlotStatusText(-3), '无预约');
      expect(venueSlotStatusText(99), '不可约');

      final slot = VenueSlot.fromJson({
        'slotId': 's1',
        'scheduleId': 'sch-1',
        'slotOrder': 3,
        'slotName': '',
        'startTime': '08:00:00',
        'endTime': '09:00:00',
        'capacity': 2,
        'bookedNums': 3,
        'status': 0,
        'reason': '',
        'price': 15,
      }, fallbackOrder: 7);
      expect(slot.bookSlot, '08:00:00-09:00:00');
      expect(slot.displayRange, '08:00-09:00');
      expect(slot.label, '08:00-09:00');
      expect(slot.selectionKey, 's1');
      expect(slot.remaining, 0);
      expect(slot.isSelectable, isTrue);
      expect(slot.statusText, '可约');
      expect(slot.isPaid, isTrue);
      expect(slot.price, 15.0);

      final fallback = VenueSlot.fromJson({
        'slotId': '',
        'scheduleId': 'sch-2',
        'slotOrder': null,
        'slotName': '晚间场',
        'startTime': '18:30',
        'endTime': '19:30',
        'status': 1,
      }, fallbackOrder: 5);
      expect(fallback.slotOrder, 5);
      expect(fallback.label, '晚间场');
      expect(fallback.selectionKey, 'sch-2_5_18:30');
      expect(fallback.isSelectable, isFalse);
      expect(fallback.isPaid, isFalse);
      expect(fallback.statusText, '已约满');
    });

    test('展示辅助函数处理 HTML、日期、星期与时间范围', () {
      expect(
        htmlToPlainText(
          '<p>第一段<br/>第二段 &amp; &nbsp;内容</p>'
          '<ul><li>规则一</li><li>规则二</li></ul>',
        ),
        '第一段\n第二段 & 内容\n• 规则一\n• 规则二',
      );
      expect(htmlToPlainText(''), '');
      expect(htmlToPlainText('<div>A&#x4e2d;&#25991;</div>'), 'A中文');
      expect(venueTimeRangeLabel('08:30:00-21:30:00'), '08:30–21:30');
      expect(venueTimeRangeLabel(''), '');
      expect(venueTimeRangeLabel('全天开放'), '全天开放');
      expect(venueDateTitle('2026-12-14'), '12月14日');
      expect(venueDateTitle('2026-02-30'), '2026-02-30');
      expect(venueWeekday('2026-12-14'), '周一');
      expect(venueWeekday('2026-12-20'), '周日');
      expect(venueWeekday('不是日期'), '');
      expect(
        venueSlotRangeLabel('2026-12-14 08:00:00-09:00:00'),
        '08:00-09:00',
      );
      expect(venueSlotRangeLabel('08:00~09:00'), '08:00-09:00');
      expect(venueSlotRangeLabel('08:00 - 09:00'), '08:00-09:00');
      expect(
        venueSlotRangeLabel('2026-12-14 08:00:00 - 09:00:00'),
        '08:00-09:00',
      );
      expect(venueSlotRangeLabel('待定'), '待定');
    });

    test('场馆摘要只接收体育场馆事件并区分金牛湖园区', () {
      final venue = VenueSummary.fromJson({
        'id': 'venue-1',
        'name': '金牛湖园区羽毛球场预约',
        'brief': '金牛湖',
        'type': {'code': 1, 'bookWay': 2},
      });
      expect(venue.isVenue, isTrue);
      expect(venue.isJinlingLake, isTrue);
      expect(venue.name, '金牛湖园区羽毛球场预约');

      final shuttle = VenueSummary.fromJson({
        'id': 'shuttle-1',
        'name': '班车预约模板',
        'type': {'code': 2, 'bookWay': 1},
      });
      expect(shuttle.isVenue, isFalse);
      expect(shuttle.isJinlingLake, isFalse);
    });

    test('活动详情解析公告 JSON 字符串与纯文本管理规定', () {
      final detail = VenueEventDetail.fromJson({
        'id': 'venue-1',
        'name': '教职工活动中心羽毛球',
        'brief': '活动中心',
        'content': '<p>请穿运动鞋入场。</p><p>离场请带走垃圾。</p>',
        'needPay': 0,
        'needApproval': 0,
        'needForm': 0,
        'needSign': 0,
        'needMeeting': 0,
        'bookPermissionStatus': 1,
        'type': {'code': 1, 'bookWay': 2},
        'extAttr': jsonEncode({
          'partList': [
            {'name': '失物招领通知', 'content': '<p>物品已送至前台。</p>'},
            {'name': '', 'content': '<p>标题为空应忽略</p>'},
          ],
        }),
      });

      expect(detail.name, '教职工活动中心羽毛球');
      expect(detail.contentText, '请穿运动鞋入场。\n离场请带走垃圾。');
      expect(detail.needApproval, 0);
      expect(detail.needForm, 0);
      expect(detail.brief, '活动中心');
      expect(detail.announcements, hasLength(1));
      expect(detail.announcements.single.title, '失物招领通知');
      expect(detail.announcements.single.content, '物品已送至前台。');

      expect(VenueAnnouncement.tryParse(null), isNull);
      expect(VenueAnnouncement.tryParse('不是 JSON'), isNull);
      expect(
        VenueAnnouncement.tryParse({'name': '无正文', 'content': ''}),
        isNull,
      );
    });

    test('我的预约列表项解析数组字段、时段与状态文案', () {
      final record = VenueMineRecord.fromJson({
        'id': 'mine-1',
        'eventId': 'venue-1',
        'eventName': '测试体育馆',
        'resourceNames': ['1号场', '2号场'],
        'bookDates': ['2026-12-14', '2026-12-15'],
        'bookDateSlots': [
          '2026-12-14 08:00:00-09:00:00',
          {'bookSlot': '09:00:00~10:00:00'},
          '2026-12-14 10:00:00-11:00:00',
        ],
        'status': 10,
        'bookStatus': 6,
        'createTime': '2026-12-13T20:00:00',
      });

      expect(record.resourceNames, '1号场、2号场');
      expect(record.bookDates, '2026-12-14、2026-12-15');
      expect(record.bookDateSlots, '08:00-09:00、09:00-10:00、10:00-11:00');
      expect(record.statusDesc, '待使用');
      expect(record.createTime, '2026-12-13 20:00:00');
      expect(record.canCancel, isTrue);

      final cancelled = VenueMineRecord.fromJson({
        'id': 'mine-2',
        'status': 6,
        'bookStatus': 4,
        'statusDesc': '已取消',
      });
      expect(cancelled.canCancel, isFalse);
      expect(cancelled.statusDesc, '已取消');

      for (final state in [1, 2, 3, 6, 11]) {
        expect(_mineRecord(bookStatus: state).canCancel, isTrue);
      }
      for (final state in [4, 5, 10, -1]) {
        expect(_mineRecord(bookStatus: state).canCancel, isFalse);
      }
    });

    test('我的预约详情解析明细、可取消时段和有效时段数', () {
      final detail = VenueMineDetail.fromJson({
        'mine': {
          'id': 'mine-1',
          'eventName': '测试体育馆',
          'resourceNames': ['1号场'],
          'bookDates': ['2026-12-14'],
          'bookDateSlots': ['2026-12-14 08:00:00-09:00:00'],
          'status': 6,
          'bookStatus': 6,
          'statusDesc': '待使用',
        },
        'resRecords': [
          {
            'resourceName': '1号场',
            'dateRecords': [
              {
                'bookDate': '2026-12-14',
                'slotRecords': [
                  {
                    'id': 's1',
                    'bookSlot': '08:00:00-09:00:00',
                    'bookNum': 1,
                    'isCancelStatus': 0,
                    'isUsed': 0,
                  },
                  {
                    'id': 's2',
                    'bookSlot': '09:00:00-10:00:00',
                    'isCancelStatus': 1,
                    'isUsed': 0,
                  },
                  {
                    'id': 's3',
                    'bookSlot': '10:00:00-11:00:00',
                    'isCancelStatus': 0,
                    'isUsed': 1,
                  },
                ],
              },
            ],
          },
        ],
      });

      expect(detail.mine.id, 'mine-1');
      expect(detail.canCancel, isTrue);
      expect(detail.records, hasLength(1));
      final slots = detail.records.single.dateRecords.single.slotRecords;
      expect(slots[0].displayRange, '08:00-09:00');
      expect(slots[0].isCancellable, isTrue);
      expect(slots[1].isCancelled, isTrue);
      expect(slots[1].isCancellable, isFalse);
      expect(slots[2].isUsed, 1);
      expect(slots[2].isCancellable, isFalse);
      expect(detail.cancellableSlotIds, ['s1']);
      expect(detail.activeSlotCount, 2);
    });

    test('日期状态映射可约、可能已满与过期', () {
      expect(const VenueDateStatus(date: '2026-12-14', status: 0).label, '可约');
      expect(
        const VenueDateStatus(date: '2026-12-15', status: 1).label,
        '可能已满',
      );
      final expired = VenueDateStatus.fromJson({
        'date': '2026-12-16',
        'status': '2',
      });
      expect(expired.label, '已过期');
      expect(
        VenueDateStatus.fromJson({'date': '2026-12-17', 'status': null}).label,
        '可约',
      );
    });
  });

  group('MeetingSpec 与场馆接口', () {
    test('MeetingSpec 使用 meeting CAS service 并注入 Referer 与 Origin', () async {
      const spec = MeetingSpec();
      expect(spec.id, 'meeting');
      expect(spec.casServiceUrl, 'http://${CampusHosts.meeting}/user/');
      expect(spec.cookieHosts, [CampusHosts.meeting]);
      expect(spec.casServiceUrl, PortalServices.meeting);

      final options = RequestOptions(path: '/');
      await spec.applyAuth(options, null);
      expect(options.headers['Referer'], PortalServices.meeting);
      expect(options.headers['Origin'], 'http://${CampusHosts.meeting}');

      Response<dynamic> response(int status, {String? body, String? location}) {
        final headers = <String, List<String>>{
          if (location != null) 'location': [location],
        };
        return Response<dynamic>(
          requestOptions: RequestOptions(path: '/'),
          statusCode: status,
          data: body,
          headers: Headers.fromMap(headers),
        );
      }

      expect(spec.isSubsystemExpired(response(401)), isTrue);
      expect(spec.isSubsystemExpired(response(403)), isTrue);
      expect(
        spec.isSubsystemExpired(
          response(
            302,
            location: 'http://${CampusHosts.authserver}/authserver/login',
          ),
        ),
        isTrue,
      );
      expect(
        spec.isSubsystemExpired(
          response(200, body: '<form id="casLoginForm"></form>'),
        ),
        isTrue,
      );
      expect(
        spec.isSubsystemExpired(response(200, body: '{"status":0}')),
        isFalse,
      );
      expect(spec.isSubsystemExpired(response(500)), isFalse);
    });

    test('落地页返回 403 时改用只读接口确认 meeting 会话', () async {
      final harness = _MeetingHarness((options) {
        expect(options.uri.path, '/api/v2/appBookGeneral/event/list');
        final pager = _requestBody(options)['pager'] as Map;
        if (pager['pageSize'] == 1) {
          return _jsonResponse({'status': 0, 'data': <Object>[]});
        }
        return _jsonResponse({
          'status': 0,
          'data': [
            {
              'id': 'venue-1',
              'name': '体育馆二楼羽毛球预约',
              'type': {'code': 1, 'bookWay': 2},
            },
          ],
        });
      }, landingStatus: 403);
      VenueBookingApi.debugExecutor = harness.executor;

      final venues = await VenueBookingApi.listVenues();
      expect(venues.single.id, 'venue-1');
      expect(harness.logins, 1);
      expect(harness.requests, hasLength(2));
      final probe = harness.requests.first;
      expect(probe.method, 'POST');
      expect(
        probe.uri.toString(),
        'http://${CampusHosts.meeting}/api/v2/appBookGeneral/event/list',
      );
      expect(_requestBody(probe), {
        'pager': {'pageNum': 1, 'pageSize': 1},
      });
      expect(probe.headers['Referer'], PortalServices.meeting);
      expect(probe.headers['Origin'], 'http://${CampusHosts.meeting}');
    });

    test('落地页返回 403 且只读接口跳转登录时判定登录失败', () async {
      final harness = _MeetingHarness(
        (options) => ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': ['http://${CampusHosts.authserver}/authserver/login'],
          },
        ),
        landingStatus: 403,
      );
      VenueBookingApi.debugExecutor = harness.executor;

      await expectLater(
        VenueBookingApi.listVenues(),
        throwsA(
          isA<PortalLoginError>().having(
            (error) => error.code,
            'code',
            'service_returned_to_login',
          ),
        ),
      );
      expect(harness.requests, hasLength(1));
      expect(harness.logins, 1);
    });

    test('场馆列表走 meeting 会话并过滤班车与会议室事件', () async {
      final harness = _MeetingHarness((options) {
        expect(
          options.uri.toString(),
          'http://${CampusHosts.meeting}/api/v2/appBookGeneral/event/list',
        );
        return _jsonResponse({
          'status': 0,
          'data': [
            {
              'id': 'venue-1',
              'name': '体育馆二楼羽毛球预约',
              'type': {'code': 1, 'bookWay': 2},
            },
            {
              'id': 'shuttle-1',
              'name': '班车预约模板',
              'type': {'code': 2, 'bookWay': 1},
            },
            {
              'id': 'room-1',
              'name': '会议室',
              'type': {'code': 1, 'bookWay': 1},
            },
            {
              'id': '',
              'name': '缺少编号',
              'type': {'code': 1, 'bookWay': 2},
            },
          ],
        });
      });
      VenueBookingApi.debugExecutor = harness.executor;

      final venues = await VenueBookingApi.listVenues();
      expect(venues.map((venue) => venue.id), ['venue-1']);
      expect(venues.single.name, '体育馆二楼羽毛球预约');
      expect(harness.logins, 1);

      final request = harness.requests.single;
      expect(request.method, 'POST');
      expect(request.headers['Referer'], PortalServices.meeting);
      expect(request.headers['Origin'], 'http://${CampusHosts.meeting}');
      expect(request.headers['Accept'], 'application/json, text/plain, */*');
      expect(_requestBody(request), {
        'pager': {'pageNum': 1, 'pageSize': 100},
      });
    });

    test('限次与开放时间规则并发拉取并按分类合并', () async {
      final harness = _MeetingHarness((options) {
        expect(options.uri.path, '/api/v2/appBookGeneral/rule/instances/list');
        final body = _requestBody(options);
        if (body['categoryCode'] == 'limitRule') {
          return _jsonResponse({
            'status': 0,
            'data': [
              {
                'definitionCode': 'onceBookSlotsLimit',
                'itemCode': 'limit_once_slots',
                'formData': {'onceBookSlots': 2},
              },
              {
                'definitionCode': 'isContinuousSlot',
                'itemCode': 'no_limit_continuous',
              },
            ],
          });
        }
        if (body['categoryCode'] == 'bookOpenRule') {
          return _jsonResponse({
            'status': 0,
            'data': [
              {
                'definitionCode': 'openTimeEveryDay',
                'itemCode': 'day_open',
                'formData': {
                  'startTime': '07:30',
                  'endTime': '23:00',
                  'type': 0,
                },
              },
            ],
          });
        }
        fail('意外的 categoryCode: ${body['categoryCode']}');
      });
      VenueBookingApi.debugExecutor = harness.executor;

      final rules = await VenueBookingApi.rules('venue-1');
      expect(rules.maxSlotsOnce, 2);
      expect(rules.isContinuousSlot, isFalse);
      expect(rules.openStartTime, '07:30');
      expect(rules.openEndTime, '23:00');
      expect(harness.logins, 1);
      expect(harness.requests, hasLength(2));
      expect(
        harness.requests
            .map((request) => _requestBody(request)['categoryCode'])
            .toSet(),
        {'limitRule', 'bookOpenRule'},
      );
      for (final request in harness.requests) {
        expect(_requestBody(request)['eventId'], 'venue-1');
      }
    });

    test('场馆、时段、我的预约与详情接口路径和解析正确', () async {
      final harness = _MeetingHarness((options) {
        final path = options.uri.path;
        if (path.endsWith('/resource/list')) {
          return _jsonResponse({
            'status': 0,
            'total': 1,
            'extdata': {'minAndMax': '08:30:00-21:30:00'},
            'data': [
              {
                'id': 'r1',
                'name': '1号场',
                'capacity': 4,
                'address': '体育馆二楼',
                'status': 1,
              },
              {'id': '', 'name': '无效场地'},
            ],
          });
        }
        if (path.endsWith('/date/visible/status/search')) {
          return _jsonResponse({
            'status': 0,
            'data': [
              {'date': '2026-12-14', 'status': 0},
              {'date': '2026-12-15', 'status': 2},
              {'date': '', 'status': 0},
            ],
          });
        }
        if (path.endsWith('/date/slot/searchByRes')) {
          return _jsonResponse({
            'status': 0,
            'data': [
              {
                'slotInfo': [
                  {
                    'slotId': 's1',
                    'scheduleId': 'sch-1',
                    'slotOrder': 1,
                    'slotName': '08:00-09:00',
                    'startTime': '08:00:00',
                    'endTime': '09:00:00',
                    'capacity': 2,
                    'bookedNums': 1,
                    'status': 0,
                    'reason': '',
                    'price': 10,
                  },
                  {'slotId': '', 'slotName': ''},
                ],
              },
            ],
          });
        }
        if (path.endsWith('/mine/list')) {
          return _jsonResponse({
            'status': 0,
            'total': 25,
            'data': [
              {
                'id': 'mine-1',
                'eventId': 'venue-1',
                'eventName': '测试体育馆',
                'resourceNames': ['1号场'],
                'bookDates': ['2026-12-14'],
                'bookDateSlots': ['2026-12-14 08:00:00-09:00:00'],
                'status': 6,
                'bookStatus': 6,
                'statusDesc': '待使用',
                'createTime': '2026-12-13 20:00:00',
              },
            ],
          });
        }
        if (path.endsWith('/mine/detail')) {
          return _jsonResponse({
            'status': 0,
            'data': {
              'mine': {
                'id': 'mine-1',
                'eventName': '测试体育馆',
                'bookStatus': 6,
                'statusDesc': '待使用',
              },
              'resRecords': [
                {
                  'resourceName': '1号场',
                  'dateRecords': [
                    {
                      'bookDate': '2026-12-14',
                      'slotRecords': [
                        {
                          'id': 's1',
                          'bookSlot': '08:00:00-09:00:00',
                          'isCancelStatus': 0,
                          'isUsed': 0,
                          'bookNum': 1,
                        },
                      ],
                    },
                  ],
                },
              ],
            },
          });
        }
        fail('意外的请求路径: $path');
      });
      VenueBookingApi.debugExecutor = harness.executor;

      final page = await VenueBookingApi.resources(
        eventId: 'venue-1',
        bookDate: '2026-12-14',
      );
      expect(page.minAndMax, '08:30:00-21:30:00');
      expect(page.resources.single.id, 'r1');
      expect(page.resources.single.address, '体育馆二楼');

      final statuses = await VenueBookingApi.dateStatuses(
        eventId: 'venue-1',
        resourceId: 'r1',
      );
      expect(statuses.map((status) => status.label), ['可约', '已过期']);

      final slots = await VenueBookingApi.slots(
        eventId: 'venue-1',
        resourceId: 'r1',
        bookDate: '2026-12-14',
      );
      expect(slots, hasLength(1));
      expect(slots.single.slotId, 's1');
      expect(slots.single.label, '08:00-09:00');
      expect(slots.single.price, 10.0);

      final mine = await VenueBookingApi.myBookings();
      expect(mine.total, 25);
      expect(mine.hasMore, isTrue);
      expect(mine.items.single.id, 'mine-1');
      expect(mine.items.single.bookDateSlots, '08:00-09:00');

      final detail = await VenueBookingApi.myBookingDetail('mine-1');
      expect(detail.canCancel, isTrue);
      expect(detail.cancellableSlotIds, ['s1']);
      expect(detail.activeSlotCount, 1);

      expect(harness.requests, hasLength(5));
      expect(harness.logins, 1);
      final bodies = harness.requests.map(_requestBody).toList();
      expect(bodies[0], {
        'bookDate': '2026-12-14',
        'eventId': 'venue-1',
        'fuzzy': '',
        'pager': {'pageNum': 1, 'pageSize': 100},
        'propertyIds': <String>[],
        'startTime': '',
        'endTime': '',
      });
      expect(bodies[1], {'eventId': 'venue-1', 'resourceId': 'r1'});
      expect(bodies[2], {
        'dateList': ['2026-12-14'],
        'eventId': 'venue-1',
        'resourceId': 'r1',
      });
      expect(bodies[3], {
        'eventName': '',
        'bookStatus': null,
        'startDate': '',
        'endDate': '',
        'pager': {'pageNum': 1, 'pageSize': 20},
        'eventId': '',
      });
      expect(bodies[4], {'bookMineId': 'mine-1'});
    });

    test('提交预约按平台结构组装 records', () async {
      final harness = _MeetingHarness(
        (options) => _jsonResponse({'status': 0}),
      );
      VenueBookingApi.debugExecutor = harness.executor;
      final slots = [
        _slot(
          1,
          id: 'slot-a',
          start: '08:00:00',
          end: '09:00:00',
          price: 15,
          scheduleId: 'sch-a',
        ),
        _slot(
          2,
          id: 'slot-b',
          start: '09:00:00',
          end: '10:00:00',
          scheduleId: 'sch-b',
        ),
      ];

      await VenueBookingApi.createBooking(
        eventId: 'venue-1',
        resourceId: 'resource-1',
        resourceName: '1号场',
        bookDate: '2026-12-14',
        slots: slots,
      );

      final request = harness.requests.single;
      expect(request.method, 'POST');
      expect(request.uri.path, '/api/v2/appBookGeneral/book/afterConfirm');
      expect(_requestBody(request), {
        'eventId': 'venue-1',
        'payAmount': 0,
        'records': [
          {
            'bookDate': '2026-12-14',
            'bookSlotId': 'slot-a',
            'bookSlot': '08:00:00-09:00:00',
            'number': 1,
            'price': 15,
            'resourceId': 'resource-1',
            'slotOrder': 1,
            'seatIds': <String>[],
            'scheduleId': 'sch-a',
            'resourceName': '1号场',
          },
          {
            'bookDate': '2026-12-14',
            'bookSlotId': 'slot-b',
            'bookSlot': '09:00:00-10:00:00',
            'number': 1,
            'price': '',
            'resourceId': 'resource-1',
            'slotOrder': 2,
            'seatIds': <String>[],
            'scheduleId': 'sch-b',
            'resourceName': '1号场',
          },
        ],
        'redirectUrl': '',
      });
    });

    test('取消预约区分整条与勾选时段请求体', () async {
      final harness = _MeetingHarness(
        (options) => _jsonResponse({'status': 0}),
      );
      VenueBookingApi.debugExecutor = harness.executor;

      await VenueBookingApi.cancelBooking(id: 'mine-1');
      await VenueBookingApi.cancelBooking(
        id: 'mine-1',
        mineRecordIds: ['s1', 's2'],
      );
      await VenueBookingApi.cancelBooking(
        id: 'mine-1',
        mineRecordIds: const [],
      );

      expect(harness.requests, hasLength(3));
      expect(harness.requests.map((request) => request.uri.path).toSet(), {
        '/api/v2/appBookGeneral/mine/cancel',
      });
      expect(harness.requests.map(_requestBody).toList(), [
        {'id': 'mine-1'},
        {
          'id': 'mine-1',
          'mineRecordIds': ['s1', 's2'],
        },
        {'id': 'mine-1'},
      ]);
    });

    test('写操作会话失效时不自动重放', () async {
      final harness = _MeetingHarness(
        (options) => _textResponse('', status: 401),
      );
      VenueBookingApi.debugExecutor = harness.executor;

      final matcher = throwsA(
        isA<PortalLoginError>().having(
          (error) => error.code,
          'code',
          'session_expired_non_idempotent',
        ),
      );
      await expectLater(
        VenueBookingApi.createBooking(
          eventId: 'venue-1',
          resourceId: 'r1',
          resourceName: '1号场',
          bookDate: '2026-12-14',
          slots: [_slot(1)],
        ),
        matcher,
      );
      expect(harness.requests, hasLength(1));
      expect(harness.logins, 1);

      await expectLater(VenueBookingApi.cancelBooking(id: 'mine-1'), matcher);
      expect(harness.requests, hasLength(2));
      expect(harness.logins, 2);
    });

    test('业务非零状态与畸形响应转换为诊断错误', () async {
      final harness = _MeetingHarness((options) {
        final path = options.uri.path;
        if (path.endsWith('/event/detail')) {
          return _jsonResponse({
            'status': 9998,
            'message': 'resourceId: 资源id不能为空',
          });
        }
        if (path.endsWith('/resource/detail')) {
          return _jsonResponse({'status': 0, 'data': 'not-a-map'});
        }
        if (path.endsWith('/resource/list')) {
          return _textResponse('');
        }
        if (path.endsWith('/mine/list')) {
          return _jsonResponse({'status': 0, 'data': null});
        }
        if (path.endsWith('/date/slot/searchByRes')) {
          return _textResponse('not-json');
        }
        return _jsonResponse({'status': 0});
      });
      VenueBookingApi.debugExecutor = harness.executor;

      await expectLater(
        VenueBookingApi.eventDetail('venue-1'),
        throwsA(
          isA<DiagnosticException>()
              .having((error) => error.code, 'code', 'service_rejected')
              .having(
                (error) => error.message,
                'message',
                '场馆预约服务返回错误：resourceId: 资源id不能为空',
              ),
        ),
      );
      await expectLater(
        VenueBookingApi.resourceDetail('r1'),
        throwsA(
          isA<DiagnosticException>().having(
            (error) => error.code,
            'code',
            'response_schema_mismatch',
          ),
        ),
      );
      await expectLater(
        VenueBookingApi.resources(eventId: 'venue-1', bookDate: '2026-12-14'),
        throwsA(
          isA<DiagnosticException>().having(
            (error) => error.code,
            'code',
            'response_empty',
          ),
        ),
      );
      await expectLater(
        VenueBookingApi.slots(
          eventId: 'venue-1',
          resourceId: 'r1',
          bookDate: '2026-12-14',
        ),
        throwsA(
          isA<DiagnosticException>().having(
            (error) => error.code,
            'code',
            'response_invalid_json',
          ),
        ),
      );
      await expectLater(
        VenueBookingApi.myBookings(),
        throwsA(
          isA<DiagnosticException>().having(
            (error) => error.code,
            'code',
            'response_schema_mismatch',
          ),
        ),
      );
      expect(harness.logins, 1);
    });
  });

  group('场馆预约控制器', () {
    test('场馆列表先检查门户绑定，重检后加载并按校区归类', () async {
      final gateway = _FakeGateway(
        bound: false,
        venues: [
          _venue('v-main-1', '体育馆二楼羽毛球预约'),
          _venue('v-jin-1', '金牛湖园区羽毛球场预约'),
          _venue('v-main-2', '教职工活动中心乒乓球预约'),
        ],
      );
      final controller = VenueListController(gateway: gateway);
      addTearDown(controller.dispose);

      await controller.start();
      expect(controller.portalBound, isFalse);
      expect(controller.loaded, isFalse);
      expect(gateway.listVenuesCalls, 0);
      expect(controller.venues, isEmpty);

      gateway.bound = true;
      await controller.recheckPortal();
      expect(controller.portalBound, isTrue);
      expect(controller.loaded, isTrue);
      expect(gateway.listVenuesCalls, 1);
      expect(controller.mainVenues.map((venue) => venue.id), [
        'v-main-1',
        'v-main-2',
      ]);
      expect(controller.jinlingVenues.map((venue) => venue.id), ['v-jin-1']);
    });

    test('场馆列表加载失败展示诊断文案并可刷新恢复', () async {
      final gateway = _FakeGateway(venues: [_venue('v1', '体育馆二楼羽毛球预约')]);
      gateway.listVenuesError = const DiagnosticException(
        '场馆列表暂不可用',
        code: 'service_rejected',
      );
      final controller = VenueListController(gateway: gateway);
      addTearDown(controller.dispose);

      await controller.start();
      expect(controller.portalBound, isTrue);
      expect(controller.error, '场馆列表暂不可用');
      expect(controller.loaded, isFalse);
      expect(controller.venues, isEmpty);

      gateway.listVenuesError = null;
      await controller.refresh();
      expect(controller.error, isNull);
      expect(controller.venues.single.id, 'v1');
    });

    test('预约页加载首日首场地，单选替换并提交所选时段', () async {
      final firstSlots = [
        _slot(1, id: 's1', start: '08:00:00', end: '09:00:00'),
        _slot(2, id: 's2', start: '09:00:00', end: '10:00:00'),
      ];
      final secondSlots = [
        _slot(3, id: 's3', start: '10:00:00', end: '11:00:00'),
      ];
      final gateway = _FakeGateway(
        detail: _eventDetail(name: '体育馆二楼羽毛球预约'),
        dates: const ['2026-12-14', '2026-12-15'],
        rules: const VenueRules(
          maxSlotsOnce: 1,
          openStartTime: '07:30',
          openEndTime: '23:00',
        ),
        resourcePages: {
          '2026-12-14': VenueResourcePage(
            minAndMax: '08:30:00-21:30:00',
            resources: [
              _resource('r1', '1号场', address: '体育馆二楼'),
              _resource('r2', '2号场'),
            ],
          ),
          '2026-12-15': VenueResourcePage(
            minAndMax: '08:30:00-21:30:00',
            resources: [_resource('r1', '1号场')],
          ),
        },
        slotsByKey: {
          '2026-12-14|r1': firstSlots,
          '2026-12-14|r2': [
            _slot(9, id: 'r2-slot', start: '18:00:00', end: '19:00:00'),
          ],
          '2026-12-15|r1': secondSlots,
        },
        statuses: const [
          VenueDateStatus(date: '2026-12-14', status: 0),
          VenueDateStatus(date: '2026-12-15', status: 1),
        ],
      );
      final controller = VenueBookingController(
        eventId: 'venue-1',
        eventName: '旧名称',
        gateway: gateway,
        clock: () => DateTime(2026, 12, 14, 12),
      );
      addTearDown(controller.dispose);

      await controller.load();
      expect(controller.title, '体育馆二楼羽毛球预约');
      expect(controller.visibleDates, ['2026-12-14', '2026-12-15']);
      expect(controller.selectedDate, '2026-12-14');
      expect(controller.resources.map((resource) => resource.id), ['r1', 'r2']);
      expect(controller.selectedResourceId, 'r1');
      expect(controller.slots, hasLength(2));
      expect(controller.minAndMax, '08:30:00-21:30:00');
      expect(controller.dateStatuses.map((status) => status.label), [
        '可约',
        '可能已满',
      ]);
      expect(controller.canSelectSlots, isTrue);
      expect(controller.canSubmit, isFalse);
      expect(controller.openNotice, isNull);

      expect(controller.toggleSlot(firstSlots[0]), isNull);
      expect(controller.selectedSlots.map((slot) => slot.slotId), ['s1']);
      expect(controller.canSubmit, isTrue);

      // 单次只能选 1 个时段时，新点选直接替换旧选择。
      expect(controller.toggleSlot(firstSlots[1]), isNull);
      expect(controller.selectedSlots.map((slot) => slot.slotId), ['s2']);
      expect(controller.isSlotSelected(firstSlots[0]), isFalse);

      // 再次点击已选时段取消选择。
      expect(controller.toggleSlot(firstSlots[1]), isNull);
      expect(controller.selectedSlots, isEmpty);
      expect(await controller.submitBooking(), '请先选择预约时段');

      controller.toggleSlot(firstSlots[1]);
      expect(await controller.submitBooking(), isNull);
      expect(gateway.created, hasLength(1));
      final created = gateway.created.single;
      expect(created.eventId, 'venue-1');
      expect(created.resourceId, 'r1');
      expect(created.resourceName, '1号场');
      expect(created.bookDate, '2026-12-14');
      expect(created.slots.map((slot) => slot.slotId), ['s2']);
      expect(controller.submitting, isFalse);
      expect(controller.selectedSlots, isEmpty);

      // 切换场地清空已选时段并重新加载时段；场地详情按需加载一次。
      controller.toggleSlot(firstSlots[0]);
      await controller.selectResource('r2');
      expect(controller.selectedResourceId, 'r2');
      expect(controller.selectedSlots, isEmpty);
      expect(controller.slots.single.slotId, 'r2-slot');
      expect(await controller.loadResourceDetail(), isNull);
      expect(controller.resourceDetail?.name, '场地');
      expect(gateway.resourceDetailCalls, 1);
      expect(await controller.loadResourceDetail(), isNull);
      expect(gateway.resourceDetailCalls, 1);

      // 切换日期清空场地选择并加载新日期的场地与时段。
      await controller.selectDate('2026-12-15');
      expect(controller.selectedDate, '2026-12-15');
      expect(controller.slots.single.slotId, 's3');
    });

    test('多选达到上限时提示并保留已选时段', () async {
      final slots = [
        _slot(1, id: 's1'),
        _slot(2, id: 's2'),
        _slot(3, id: 's3'),
      ];
      final gateway = _FakeGateway(
        rules: const VenueRules(maxSlotsOnce: 2),
        resourcePages: {
          '2026-12-14': VenueResourcePage(
            minAndMax: '',
            resources: [_resource('r1', '1号场')],
          ),
        },
        slotsByKey: {'2026-12-14|r1': slots},
      );
      final controller = VenueBookingController(
        eventId: 'venue-1',
        gateway: gateway,
        clock: () => DateTime(2026, 12, 14, 12),
      );
      addTearDown(controller.dispose);
      await controller.load();

      expect(controller.toggleSlot(slots[0]), isNull);
      expect(controller.toggleSlot(slots[1]), isNull);
      expect(controller.toggleSlot(slots[2]), '最多可以选择2个时段');
      expect(controller.selectedSlots.map((slot) => slot.slotId), ['s1', 's2']);
      expect(controller.toggleSlot(slots[0]), isNull);
      expect(controller.selectedSlots.map((slot) => slot.slotId), ['s2']);
      expect(controller.toggleSlot(slots[2]), isNull);
      expect(controller.selectedSlots.map((slot) => slot.slotId), ['s2', 's3']);
    });

    test('连续时段规则补齐相邻区间，不跳过不可约时段并限制最大数量', () async {
      final slots = [
        _slot(1, id: 's1'),
        _slot(2, id: 's2', status: 1),
        _slot(3, id: 's3'),
        _slot(4, id: 's4'),
        _slot(5, id: 's5'),
      ];
      final gateway = _FakeGateway(
        rules: const VenueRules(maxSlotsOnce: 2, isContinuousSlot: true),
        resourcePages: {
          '2026-12-14': VenueResourcePage(
            minAndMax: '',
            resources: [_resource('r1', '1号场')],
          ),
        },
        slotsByKey: {'2026-12-14|r1': slots},
      );
      final controller = VenueBookingController(
        eventId: 'venue-1',
        gateway: gateway,
        clock: () => DateTime(2026, 12, 14, 12),
      );
      addTearDown(controller.dispose);
      await controller.load();

      expect(controller.toggleSlot(slots[0]), isNull);
      expect(controller.selectedSlots.map((slot) => slot.slotId), ['s1']);
      // 中间隔了不可约时段，不能跳过它拼成不连续的选择。
      expect(controller.toggleSlot(slots[2]), '所选时段需连续且均可预约');
      expect(controller.selectedSlots.map((slot) => slot.slotId), ['s1']);
      expect(controller.toggleSlot(slots[1]), isNull);
      expect(controller.selectedSlots.map((slot) => slot.slotId), ['s1']);

      expect(controller.toggleSlot(slots[0]), isNull);
      expect(controller.selectedSlots, isEmpty);

      // 反向点选相邻时段会补齐成连续区间，并按时间顺序排列。
      expect(controller.toggleSlot(slots[3]), isNull);
      expect(controller.toggleSlot(slots[2]), isNull);
      expect(controller.selectedSlots.map((slot) => slot.slotId), ['s3', 's4']);
      expect(controller.toggleSlot(slots[4]), '最多可以选择2个时段');
      expect(controller.selectedSlots.map((slot) => slot.slotId), ['s3', 's4']);

      // 取消较早的已选时段，会连同其后的已选时段一起清空。
      expect(controller.toggleSlot(slots[2]), isNull);
      expect(controller.selectedSlots, isEmpty);

      expect(controller.toggleSlot(slots[3]), isNull);
      expect(controller.toggleSlot(slots[2]), isNull);
      expect(controller.toggleSlot(slots[3]), isNull);
      expect(controller.selectedSlots.map((slot) => slot.slotId), ['s3']);
    });

    test('不在每日开放时段时提示并禁止选择与提交', () async {
      final slots = [_slot(1, id: 's1')];
      final gateway = _FakeGateway(
        rules: const VenueRules(
          openStartTime: '07:30',
          openEndTime: '23:00',
          openStartType: 1,
        ),
        resourcePages: {
          '2026-12-14': VenueResourcePage(
            minAndMax: '',
            resources: [_resource('r1', '1号场')],
          ),
        },
        slotsByKey: {'2026-12-14|r1': slots},
      );
      final controller = VenueBookingController(
        eventId: 'venue-1',
        gateway: gateway,
        clock: () => DateTime(2026, 12, 14, 7, 15),
      );
      addTearDown(controller.dispose);
      await controller.load();

      expect(controller.openNotice, '预约每日开放时间为 07:30 至 次日 23:00');
      expect(controller.canSelectSlots, isFalse);
      expect(controller.canSubmit, isFalse);
      expect(controller.toggleSlot(slots.single), '预约每日开放时间为 07:30 至 次日 23:00');
      expect(controller.selectedSlots, isEmpty);
      expect(controller.slots, hasLength(1));
    });

    test('需要审批或表单的场馆提交前拦截并保留选择', () async {
      for (final detail in [
        _eventDetail(needApproval: 1),
        _eventDetail(needForm: 1),
      ]) {
        final slots = [_slot(1, id: 's1')];
        final gateway = _FakeGateway(
          detail: detail,
          resourcePages: {
            '2026-12-14': VenueResourcePage(
              minAndMax: '',
              resources: [_resource('r1', '1号场')],
            ),
          },
          slotsByKey: {'2026-12-14|r1': slots},
        );
        final controller = VenueBookingController(
          eventId: 'venue-1',
          gateway: gateway,
          clock: () => DateTime(2026, 12, 14, 12),
        );
        addTearDown(controller.dispose);
        await controller.load();
        controller.toggleSlot(slots.single);

        expect(await controller.submitBooking(), '该场馆需要填写表单或审批，请前往学校平台办理');
        expect(gateway.created, isEmpty);
        expect(controller.selectedSlots, hasLength(1));
        expect(controller.submitting, isFalse);
      }
    });

    test('预约提交失败保留已选时段，允许修正后重试', () async {
      final slots = [_slot(1, id: 's1')];
      final gateway = _FakeGateway(
        resourcePages: {
          '2026-12-14': VenueResourcePage(
            minAndMax: '',
            resources: [_resource('r1', '1号场')],
          ),
        },
        slotsByKey: {'2026-12-14|r1': slots},
      );
      final controller = VenueBookingController(
        eventId: 'venue-1',
        gateway: gateway,
        clock: () => DateTime(2026, 12, 14, 12),
      );
      addTearDown(controller.dispose);
      await controller.load();
      controller.toggleSlot(slots.single);

      gateway.createError = const PortalNetworkError('无法连接校园网络，请检查网络后重试');
      expect(await controller.submitBooking(), '无法连接校园网络，请检查网络后重试');
      expect(gateway.created, isEmpty);
      expect(controller.selectedSlots.map((slot) => slot.slotId), ['s1']);
      expect(controller.submitting, isFalse);

      gateway.createError = null;
      expect(await controller.submitBooking(), isNull);
      expect(gateway.created, hasLength(1));
      expect(controller.selectedSlots, isEmpty);
    });

    test('首次加载、时段与场地详情失败时给出提示并可重试', () async {
      final slots = [_slot(1, id: 's1')];
      final gateway = _FakeGateway(
        resourcePages: {
          '2026-12-14': VenueResourcePage(
            minAndMax: '',
            resources: [_resource('r1', '1号场')],
          ),
        },
        slotsByKey: {'2026-12-14|r1': slots},
      );
      gateway.detailError = const DiagnosticException(
        '场馆信息暂时无法获取',
        code: 'service_rejected',
      );
      final controller = VenueBookingController(
        eventId: 'venue-1',
        gateway: gateway,
        clock: () => DateTime(2026, 12, 14, 12),
      );
      addTearDown(controller.dispose);

      await controller.load();
      expect(controller.error, '场馆信息暂时无法获取');
      expect(controller.initialLoading, isFalse);
      expect(controller.detail, isNull);

      gateway.detailError = null;
      gateway.slotsError = const DiagnosticException(
        '时段暂不可用',
        code: 'service_rejected',
      );
      await controller.load();
      expect(controller.error, isNull);
      expect(controller.detail, isNotNull);
      expect(controller.slotsError, '时段暂不可用');
      expect(controller.slots, isEmpty);
      expect(controller.canSelectSlots, isFalse);

      gateway.slotsError = null;
      await controller.retrySlots();
      expect(controller.slotsError, isNull);
      expect(controller.slots.single.slotId, 's1');
      expect(controller.canSelectSlots, isTrue);

      gateway.resourceDetailError = const DiagnosticException(
        '场地详情暂不可用',
        code: 'service_rejected',
      );
      expect(await controller.loadResourceDetail(), '场地详情暂不可用');
      expect(controller.resourceDetail, isNull);
      expect(controller.detailLoading, isFalse);

      gateway.resourceDetailError = null;
      expect(await controller.loadResourceDetail(), isNull);
      expect(controller.resourceDetail?.id, 'r1');
    });

    test('提交成功立即返回并在后台刷新时段，提交期间拒绝重载', () async {
      final slots = [_slot(1, id: 's1'), _slot(2, id: 's2')];
      final gateway = _FakeGateway(
        resourcePages: {
          '2026-12-14': VenueResourcePage(
            minAndMax: '',
            resources: [_resource('r1', '1号场')],
          ),
        },
        slotsByKey: {'2026-12-14|r1': slots},
      );
      final controller = VenueBookingController(
        eventId: 'venue-1',
        gateway: gateway,
        clock: () => DateTime(2026, 12, 14, 12),
      );
      addTearDown(controller.dispose);
      await controller.load();
      expect(gateway.slotsCalls, 1);
      controller.toggleSlot(slots.first);

      final createGate = Completer<void>();
      gateway.createGate = () => createGate.future;
      final pending = controller.submitBooking();
      expect(controller.submitting, isTrue);

      await controller.reloadCurrent();
      await controller.load();
      expect(gateway.slotsCalls, 1);
      expect(controller.detail, isNotNull);
      expect(controller.selectedSlots.map((slot) => slot.slotId), ['s1']);

      final slotsGate = Completer<void>();
      gateway.slotsGate = (call) async {
        if (call >= 2) await slotsGate.future;
      };
      createGate.complete();
      expect(await pending, isNull);
      expect(gateway.created, hasLength(1));
      expect(controller.selectedSlots, isEmpty);
      expect(controller.submitting, isFalse);
      expect(controller.slotsLoading, isTrue);
      expect(gateway.slotsCalls, 2);

      slotsGate.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(controller.slotsLoading, isFalse);
      expect(controller.slots, hasLength(2));
      expect(controller.canSubmit, isFalse);
    });

    test('场地详情加载去重，切换场地后丢弃过期结果并复位加载态', () async {
      final gateway = _FakeGateway(
        resourcePages: {
          '2026-12-14': VenueResourcePage(
            minAndMax: '',
            resources: [_resource('r1', '1号场'), _resource('r2', '2号场')],
          ),
        },
        slotsByKey: {
          '2026-12-14|r1': [_slot(1, id: 's1')],
          '2026-12-14|r2': [_slot(2, id: 's2')],
        },
      );
      final controller = VenueBookingController(
        eventId: 'venue-1',
        gateway: gateway,
        clock: () => DateTime(2026, 12, 14, 12),
      );
      addTearDown(controller.dispose);
      await controller.load();

      final detailGate = Completer<void>();
      gateway.resourceDetailGate = (resourceId, call) async {
        if (call == 1) await detailGate.future;
      };
      final pending = controller.loadResourceDetail();
      expect(controller.detailLoading, isTrue);
      expect(gateway.resourceDetailCalls, 1);

      // 加载中重复触发不会再次发请求。
      expect(await controller.loadResourceDetail(), isNull);
      expect(gateway.resourceDetailCalls, 1);

      // 请求期间切换到另一块场地，旧结果应被丢弃且加载态立即复位。
      await controller.selectResource('r2');
      expect(controller.selectedResourceId, 'r2');
      expect(controller.detailLoading, isFalse);

      detailGate.complete();
      expect(await pending, isNull);
      expect(controller.resourceDetail, isNull);
      expect(controller.detailLoading, isFalse);

      expect(await controller.loadResourceDetail(), isNull);
      expect(gateway.resourceDetailCalls, 2);
      expect(controller.resourceDetail?.id, 'r2');
      expect(controller.detailLoading, isFalse);
    });

    test('load 重新加载会清空选择与场地详情缓存', () async {
      final gateway = _FakeGateway(
        detail: _eventDetail(name: '旧场馆名称'),
        resourcePages: {
          '2026-12-14': VenueResourcePage(
            minAndMax: '',
            resources: [_resource('r1', '1号场'), _resource('r2', '2号场')],
          ),
        },
        slotsByKey: {
          '2026-12-14|r1': [_slot(1, id: 's1')],
          '2026-12-14|r2': [_slot(2, id: 's2')],
        },
      );
      final controller = VenueBookingController(
        eventId: 'venue-1',
        gateway: gateway,
        clock: () => DateTime(2026, 12, 14, 12),
      );
      addTearDown(controller.dispose);
      await controller.load();

      await controller.selectResource('r2');
      controller.toggleSlot(gateway.slotsByKey['2026-12-14|r2']!.single);
      expect(await controller.loadResourceDetail(), isNull);
      expect(controller.resourceDetail?.id, 'r2');
      expect(controller.selectedSlots, hasLength(1));

      gateway.detail = _eventDetail(name: '重新加载后的场馆');
      await controller.load();
      expect(controller.detail?.name, '重新加载后的场馆');
      expect(controller.selectedDate, '2026-12-14');
      expect(controller.selectedResourceId, 'r1');
      expect(controller.resourceDetail, isNull);
      expect(controller.detailLoading, isFalse);
      expect(controller.selectedSlots, isEmpty);
      expect(controller.slots.single.slotId, 's1');
      expect(controller.resourcesLoading, isFalse);
      expect(controller.slotsLoading, isFalse);
      expect(controller.error, isNull);
      expect(gateway.slotsCalls, 3);
    });

    test('我的预约列表刷新、翻页去重并保留已有列表', () async {
      final m1 = _mineRecord(id: 'mine-1', eventName: '场馆一');
      final m2 = _mineRecord(id: 'mine-2', eventName: '场馆二');
      final m3 = _mineRecord(id: 'mine-3', eventName: '场馆三');
      final gateway = _FakeGateway(
        minePages: {
          1: VenueMinePage(total: 3, items: [m1, m2]),
          2: VenueMinePage(total: 3, items: [m2, m3]),
        },
      );
      final controller = VenueMineController(gateway: gateway);
      addTearDown(controller.dispose);

      await controller.refresh();
      expect(controller.items.map((item) => item.id), ['mine-1', 'mine-2']);
      expect(controller.total, 3);
      expect(controller.hasMore, isTrue);
      expect(controller.loading, isFalse);
      expect(controller.loaded, isTrue);

      gateway.mineError = const DiagnosticException(
        '翻页失败提示',
        code: 'service_rejected',
      );
      expect(await controller.loadMore(), '翻页失败提示');
      expect(controller.items.map((item) => item.id), ['mine-1', 'mine-2']);
      expect(controller.loadingMore, isFalse);
      expect(gateway.minePagesRequested, [1, 2]);

      gateway.mineError = null;
      expect(await controller.loadMore(), isNull);
      expect(controller.items.map((item) => item.id), [
        'mine-1',
        'mine-2',
        'mine-3',
      ]);
      expect(controller.hasMore, isFalse);
      expect(await controller.loadMore(), isNull);
      expect(gateway.minePagesRequested, [1, 2, 2]);

      gateway.mineError = const DiagnosticException(
        '我的预约暂不可用',
        code: 'service_rejected',
      );
      await controller.refresh();
      expect(controller.error, '我的预约暂不可用');
      expect(controller.items, hasLength(3));
    });

    test('翻页被刷新抢先时会复位加载状态且不追加过期结果', () async {
      final m1 = _mineRecord(id: 'mine-1', eventName: '场馆一');
      final m2 = _mineRecord(id: 'mine-2', eventName: '场馆二');
      final m3 = _mineRecord(id: 'mine-3', eventName: '场馆三');
      final gateway = _FakeGateway(
        minePages: {
          1: VenueMinePage(total: 3, items: [m1, m2]),
          2: VenueMinePage(total: 3, items: [m2, m3]),
        },
      );
      final controller = VenueMineController(gateway: gateway);
      addTearDown(controller.dispose);
      await controller.refresh();

      final gate = Completer<void>();
      gateway.mineGate = (page) async {
        if (page == 2) await gate.future;
      };
      final pending = controller.loadMore();
      expect(controller.loadingMore, isTrue);

      gateway.mineGate = null;
      final refreshedM1 = _mineRecord(id: 'mine-9', eventName: '刷新后的场馆');
      gateway.minePages[1] = VenueMinePage(total: 2, items: [refreshedM1]);
      await controller.refresh();
      expect(controller.items.map((item) => item.id), ['mine-9']);

      gate.complete();
      expect(await pending, isNull);
      expect(controller.loadingMore, isFalse);
      expect(controller.items.map((item) => item.id), ['mine-9']);

      gateway.minePages[2] = VenueMinePage(total: 2, items: [m3]);
      expect(await controller.loadMore(), isNull);
      expect(controller.loadingMore, isFalse);
      expect(controller.items.map((item) => item.id), ['mine-9', 'mine-3']);
    });

    test('预约详情取消支持整条与勾选，失败时保留状态可重试', () async {
      final gateway = _FakeGateway(mineDetail: _mineDetail());
      final controller = VenueDetailController(
        bookMineId: 'mine-1',
        gateway: gateway,
      );
      addTearDown(controller.dispose);

      await controller.load();
      expect(controller.loading, isFalse);
      expect(controller.error, isNull);
      expect(controller.detail?.canCancel, isTrue);
      expect(controller.detail?.cancellableSlotIds, ['slot-1', 'slot-2']);
      expect(controller.detail?.activeSlotCount, 2);

      expect(await controller.cancel(mineRecordIds: const []), '请先选择要取消的时段');
      expect(gateway.cancelled, isEmpty);

      expect(await controller.cancel(mineRecordIds: ['slot-1']), isNull);
      expect(gateway.cancelled.single.id, 'mine-1');
      expect(gateway.cancelled.single.mineRecordIds, ['slot-1']);
      expect(controller.cancelling, isFalse);

      expect(await controller.cancel(), isNull);
      expect(gateway.cancelled.last.id, 'mine-1');
      expect(gateway.cancelled.last.mineRecordIds, isNull);

      gateway.cancelError = const DiagnosticException(
        '取消预约失败提示',
        code: 'service_rejected',
      );
      expect(await controller.cancel(), '取消预约失败提示');
      expect(gateway.cancelled, hasLength(2));
      expect(controller.cancelling, isFalse);

      gateway.cancelError = null;
      expect(await controller.cancel(), isNull);
      expect(gateway.cancelled, hasLength(3));
    });

    test('不可取消状态与详情加载失败时拦截取消', () async {
      final blockedGateway = _FakeGateway(
        mineDetail: _mineDetail(
          mine: _mineRecord(bookStatus: 4, statusDesc: '已取消'),
        ),
      );
      final blocked = VenueDetailController(
        bookMineId: 'mine-1',
        gateway: blockedGateway,
      );
      addTearDown(blocked.dispose);
      await blocked.load();
      expect(blocked.detail?.canCancel, isFalse);
      expect(await blocked.cancel(), '当前预约状态不可取消');
      expect(blockedGateway.cancelled, isEmpty);

      final failedGateway = _FakeGateway()
        ..mineDetailError = const DiagnosticException(
          '预约详情暂不可用',
          code: 'service_rejected',
        );
      final failed = VenueDetailController(
        bookMineId: 'mine-1',
        gateway: failedGateway,
      );
      addTearDown(failed.dispose);
      await failed.load();
      expect(failed.loading, isFalse);
      expect(failed.error, '预约详情暂不可用');
      expect(failed.detail, isNull);
      expect(await failed.cancel(), '预约详情尚未加载');
    });
  });

  group('场馆预约页面', () {
    testWidgets('场馆预约页选择时段、确认提交成功后弹窗可进入我的预约', (tester) async {
      final slotOpen = _slot(1, id: 's1', start: '08:00:00', end: '09:00:00');
      final slotFull = _slot(
        2,
        id: 's2',
        start: '09:00:00',
        end: '10:00:00',
        status: 1,
        bookedNums: 4,
      );
      final gateway = _FakeGateway(
        detail: _eventDetail(name: '体育馆二楼羽毛球预约', brief: '体育馆二楼'),
        rules: const VenueRules(
          maxSlotsOnce: 1,
          openStartTime: '07:30',
          openEndTime: '23:00',
        ),
        resourcePages: {
          '2026-12-14': VenueResourcePage(
            minAndMax: '08:30:00-21:30:00',
            resources: [_resource('r1', '1号场', address: '体育馆二楼')],
          ),
        },
        slotsByKey: {
          '2026-12-14|r1': [slotOpen, slotFull],
        },
        statuses: const [VenueDateStatus(date: '2026-12-14', status: 0)],
        resourceDetail: const VenueResourceDetail(
          id: 'r1',
          name: '1号场',
          address: '体育馆二楼',
          capacity: 4,
          description: '',
          detail: '',
        ),
      );
      final controller = VenueBookingController(
        eventId: 'venue-1',
        eventName: '体育馆二楼羽毛球预约',
        gateway: gateway,
        clock: () => DateTime(2026, 12, 14, 12),
      );
      addTearDown(controller.dispose);
      await controller.load();

      bool? result;
      await _pumpHost(
        tester,
        label: '打开预约页',
        builder: (_) => VenueBookingDetailPage(
          eventId: 'venue-1',
          controller: controller,
          autoLoad: false,
        ),
        onResult: (value) => result = value,
      );

      expect(find.text('选择日期'), findsOneWidget);
      expect(find.text('选择场地'), findsOneWidget);
      expect(find.text('选择时段'), findsOneWidget);
      expect(find.text('08:00-09:00'), findsOneWidget);
      expect(find.text('已约满'), findsOneWidget);

      await tester.tap(find.text('08:00-09:00'));
      await tester.pumpAndSettle();
      expect(controller.selectedSlots.map((slot) => slot.slotId), ['s1']);
      expect(find.textContaining('已选 1 个时段'), findsOneWidget);

      // 已约满时段不可点选。
      await tester.tap(find.text('09:00-10:00'));
      await tester.pumpAndSettle();
      expect(controller.selectedSlots.map((slot) => slot.slotId), ['s1']);

      await tester.tap(find.widgetWithText(FilledButton, '确认预约'));
      await tester.pumpAndSettle();
      expect(find.text('确认预约信息'), findsOneWidget);
      expect(find.text('12月14日 周一'), findsOneWidget);

      await tester.tap(find.byKey(const Key('venue_submit_confirm')));
      await tester.pumpAndSettle();
      expect(gateway.created, hasLength(1));
      expect(gateway.created.single.slots.map((slot) => slot.slotId), ['s1']);
      expect(find.text('预约成功'), findsOneWidget);
      expect(find.text('您已预约成功！'), findsOneWidget);

      await tester.tap(find.byKey(const Key('venue_success_view_mine')));
      await tester.pumpAndSettle();
      expect(result, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('不在每日开放时段时展示提示并禁用时段与确认按钮', (tester) async {
      final slot = _slot(1, id: 's1');
      final gateway = _FakeGateway(
        detail: _eventDetail(name: '体育馆二楼羽毛球预约'),
        rules: const VenueRules(openStartTime: '07:30', openEndTime: '23:00'),
        resourcePages: {
          '2026-12-14': VenueResourcePage(
            minAndMax: '08:30:00-21:30:00',
            resources: [_resource('r1', '1号场')],
          ),
        },
        slotsByKey: {
          '2026-12-14|r1': [slot],
        },
      );
      final controller = VenueBookingController(
        eventId: 'venue-1',
        eventName: '体育馆二楼羽毛球预约',
        gateway: gateway,
        clock: () => DateTime(2026, 12, 14, 7, 0),
      );
      addTearDown(controller.dispose);
      await controller.load();

      bool? result;
      await _pumpHost(
        tester,
        label: '打开预约页',
        builder: (_) => VenueBookingDetailPage(
          eventId: 'venue-1',
          controller: controller,
          autoLoad: false,
        ),
        onResult: (value) => result = value,
      );

      expect(find.textContaining('预约每日开放时间为 07:30 至 23:00'), findsOneWidget);
      await tester.tap(find.text('08:00-09:00'));
      await tester.pumpAndSettle();
      expect(controller.selectedSlots, isEmpty);
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '确认预约'),
      );
      expect(button.onPressed, isNull);
      expect(result, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('场馆信息加载失败时显示错误并可重试', (tester) async {
      final gateway = _FakeGateway(
        resourcePages: {
          '2026-12-14': VenueResourcePage(
            minAndMax: '',
            resources: [_resource('r1', '1号场')],
          ),
        },
        slotsByKey: {
          '2026-12-14|r1': [_slot(1, id: 's1')],
        },
      );
      gateway.detailError = const DiagnosticException(
        '场馆信息暂时无法获取',
        code: 'service_rejected',
      );
      final controller = VenueBookingController(
        eventId: 'venue-1',
        gateway: gateway,
        clock: () => DateTime(2026, 12, 14, 12),
      );
      addTearDown(controller.dispose);

      bool? result;
      await _pumpHost(
        tester,
        label: '打开预约页',
        builder: (_) =>
            VenueBookingDetailPage(eventId: 'venue-1', controller: controller),
        onResult: (value) => result = value,
      );

      expect(find.text('场馆信息暂时无法获取'), findsOneWidget);
      gateway.detailError = null;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.text('选择时段'), findsOneWidget);
      expect(find.text('08:00-09:00'), findsOneWidget);
      expect(result, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('我的预约详情整条取消需二次确认，成功后返回并提示', (tester) async {
      final gateway = _FakeGateway(mineDetail: _mineDetail());
      final controller = VenueDetailController(
        bookMineId: 'mine-1',
        gateway: gateway,
      );
      addTearDown(controller.dispose);
      await controller.load();

      bool? result;
      await _pumpHost(
        tester,
        label: '打开详情',
        builder: (_) => VenueMineDetailPage(
          bookMineId: 'mine-1',
          controller: controller,
          autoLoad: false,
        ),
        onResult: (value) => result = value,
      );

      expect(find.text('预约详情'), findsOneWidget);
      expect(find.text('测试体育馆'), findsOneWidget);
      expect(find.text('08:00-09:00'), findsOneWidget);
      expect(find.text('09:00-10:00'), findsOneWidget);
      expect(find.byType(Checkbox), findsNWidgets(2));

      await tester.tap(find.widgetWithText(FilledButton, '取消预约'));
      await tester.pumpAndSettle();
      expect(find.text('请确认是否取消该记录下的所有预约？'), findsOneWidget);

      await tester.tap(find.byKey(const Key('venue_cancel_confirm')));
      await tester.pumpAndSettle();
      expect(gateway.cancelled, hasLength(1));
      expect(gateway.cancelled.single.id, 'mine-1');
      expect(gateway.cancelled.single.mineRecordIds, isNull);
      expect(result, isTrue);
      expect(find.text('取消成功'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('我的预约详情勾选时段后只取消所选时段', (tester) async {
      final gateway = _FakeGateway(mineDetail: _mineDetail());
      final controller = VenueDetailController(
        bookMineId: 'mine-1',
        gateway: gateway,
      );
      addTearDown(controller.dispose);
      await controller.load();

      bool? result;
      await _pumpHost(
        tester,
        label: '打开详情',
        builder: (_) => VenueMineDetailPage(
          bookMineId: 'mine-1',
          controller: controller,
          autoLoad: false,
        ),
        onResult: (value) => result = value,
      );

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(find.text('取消所选时段（1）'), findsOneWidget);

      // 再点一次取消勾选，按钮回到整条取消。
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, '取消预约'), findsOneWidget);

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '取消所选时段（1）'));
      await tester.pumpAndSettle();
      expect(find.text('确定取消选中的 1 个时段吗？'), findsOneWidget);

      await tester.tap(find.byKey(const Key('venue_cancel_confirm')));
      await tester.pumpAndSettle();
      expect(gateway.cancelled, hasLength(1));
      expect(gateway.cancelled.single.mineRecordIds, ['slot-1']);
      expect(result, isTrue);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('不可取消的预约详情不显示取消入口和勾选框', (tester) async {
      final gateway = _FakeGateway(
        mineDetail: _mineDetail(
          mine: _mineRecord(bookStatus: 4, statusDesc: '已取消'),
          records: [
            VenueResourceRecord(
              resourceName: '1号场',
              dateRecords: [
                VenueDateRecord(
                  bookDate: '2026-12-14',
                  slotRecords: [
                    _slotRecord(
                      'slot-1',
                      '08:00:00-09:00:00',
                      isCancelStatus: 1,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      );
      final controller = VenueDetailController(
        bookMineId: 'mine-1',
        gateway: gateway,
      );
      addTearDown(controller.dispose);
      await controller.load();

      bool? result;
      await _pumpHost(
        tester,
        label: '打开详情',
        builder: (_) => VenueMineDetailPage(
          bookMineId: 'mine-1',
          controller: controller,
          autoLoad: false,
        ),
        onResult: (value) => result = value,
      );

      expect(find.text('已取消'), findsWidgets);
      expect(find.text('08:00-09:00'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      expect(find.text('取消预约'), findsNothing);
      expect(result, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('取消失败提示错误并停留在详情页', (tester) async {
      final gateway = _FakeGateway(mineDetail: _mineDetail());
      gateway.cancelError = const DiagnosticException(
        '取消失败，请稍后重试',
        code: 'service_rejected',
      );
      final controller = VenueDetailController(
        bookMineId: 'mine-1',
        gateway: gateway,
      );
      addTearDown(controller.dispose);
      await controller.load();

      bool? result;
      await _pumpHost(
        tester,
        label: '打开详情',
        builder: (_) => VenueMineDetailPage(
          bookMineId: 'mine-1',
          controller: controller,
          autoLoad: false,
        ),
        onResult: (value) => result = value,
      );

      await tester.tap(find.widgetWithText(FilledButton, '取消预约'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('venue_cancel_confirm')));
      await tester.pumpAndSettle();

      expect(find.text('取消失败，请稍后重试'), findsOneWidget);
      expect(result, isNull);
      expect(find.text('预约详情'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('场馆预约主页未绑定时整页显示门户引导', (tester) async {
      final gateway = _FakeGateway(bound: false);
      final listController = VenueListController(gateway: gateway);
      final mineController = VenueMineController(gateway: gateway);
      addTearDown(listController.dispose);
      addTearDown(mineController.dispose);

      await _pumpPage(
        tester,
        VenueBookingPage(
          listController: listController,
          mineController: mineController,
        ),
        size: const Size(430, 900),
      );

      expect(find.text('场馆预约'), findsOneWidget);
      expect(find.text('先绑定统一门户'), findsOneWidget);
      expect(find.text('场馆'), findsNothing);
      expect(find.text('我的预约'), findsNothing);
      expect(gateway.listVenuesCalls, 0);
      expect(gateway.minePagesRequested, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('场馆预约主页按校区列出场馆并可切到我的预约', (tester) async {
      final record = _mineRecord(id: 'mine-1', eventName: '体育馆二楼羽毛球预约');
      final gateway = _FakeGateway(
        venues: [
          _venue('venue-1', '体育馆二楼羽毛球预约'),
          _venue('venue-2', '金牛湖园区羽毛球场预约'),
        ],
        minePages: {
          1: VenueMinePage(total: 1, items: [record]),
        },
      );
      final listController = VenueListController(gateway: gateway);
      final mineController = VenueMineController(gateway: gateway);
      addTearDown(listController.dispose);
      addTearDown(mineController.dispose);

      await _pumpPage(
        tester,
        VenueBookingPage(
          listController: listController,
          mineController: mineController,
        ),
      );

      expect(find.text('场馆'), findsOneWidget);
      expect(find.text('我的预约'), findsOneWidget);
      expect(find.text('主校区'), findsOneWidget);
      expect(find.text('金牛湖园区'), findsOneWidget);
      expect(find.text('体育馆二楼羽毛球预约'), findsOneWidget);
      expect(find.text('金牛湖园区羽毛球场预约'), findsOneWidget);
      expect(gateway.minePagesRequested, [1]);

      await tester.tap(find.text('我的预约'));
      await tester.pumpAndSettle();
      expect(find.text('预约场地'), findsOneWidget);
      expect(find.text('待使用'), findsOneWidget);
      expect(find.text('1号场'), findsOneWidget);
      expect(find.text('08:00-09:00、09:00-10:00'), findsOneWidget);
      expect(find.text('2026-12-13 20:00:00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('主页准备阶段不等待场馆列表，绑定后并行刷新场馆与我的预约', (tester) async {
      final listGate = Completer<void>();
      final mineGate = Completer<void>();
      final record = _mineRecord(id: 'mine-1', eventName: '体育馆二楼羽毛球预约');
      final gateway = _FakeGateway(
        venues: [_venue('venue-1', '体育馆二楼羽毛球预约')],
        minePages: {
          1: VenueMinePage(total: 1, items: [record]),
        },
      );
      gateway.listVenuesGate = () => listGate.future;
      gateway.mineGate = (pageNum) async {
        if (pageNum == 1) await mineGate.future;
      };
      final listController = VenueListController(gateway: gateway);
      final mineController = VenueMineController(gateway: gateway);
      addTearDown(listController.dispose);
      addTearDown(mineController.dispose);

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(430, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          theme: appLightTheme(),
          home: VenueBookingPage(
            listController: listController,
            mineController: mineController,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // 列表请求仍被挂起，但页签已经显示，两个列表并行发起。
      expect(find.text('场馆'), findsOneWidget);
      expect(find.text('我的预约'), findsOneWidget);
      expect(find.text('正在加载场馆列表…'), findsOneWidget);
      expect(find.text('体育馆二楼羽毛球预约'), findsNothing);
      expect(gateway.listVenuesCalls, 1);
      expect(gateway.minePagesRequested, [1]);

      listGate.complete();
      mineGate.complete();
      await tester.pumpAndSettle();
      expect(find.text('主校区'), findsOneWidget);
      expect(find.text('体育馆二楼羽毛球预约'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
