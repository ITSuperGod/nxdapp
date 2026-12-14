import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/auth/portal_http.dart' show portalLog;
import '../../core/auth/portal_session.dart';
import '../../core/auth/safe_message.dart';
import '../../core/auth/service_auth_spec.dart';
import '../../core/auth/session_executor.dart';
import '../../core/config/campus_config.dart';
import '../../core/logging/diagnostic_error.dart';
import 'venue_booking_models.dart';

/// 场馆预约（会议室平台 `appBookGeneral` 接口）的网络入口。
///
/// 所有请求统一经 [SessionExecutor] + [MeetingSpec] 发送，登录复用统一门户
/// 的 CAS 会话；查询最多重放一次，预约与取消属于写操作，失效时不自动重放。
class VenueBookingApi {
  VenueBookingApi._();

  static const _service = 'meeting';
  static final _apiBase = 'http://${CampusHosts.meeting}/api/v2/appBookGeneral';
  static const _spec = MeetingSpec();

  /// 测试时替换统一鉴权执行器。
  @visibleForTesting
  static SessionExecutor? debugExecutor;

  static SessionExecutor get _executor =>
      debugExecutor ?? PortalSession.instance.executor;

  /// 拉取全部可预约的体育场馆（过滤平台里的班车预约模板）。
  static Future<List<VenueSummary>> listVenues() async {
    final body = await _post('event/list', {
      'pager': {'pageNum': 1, 'pageSize': 100},
    }, endpoint: 'event.list');
    final data = body['data'];
    if (data is! List) throw _schema('event.list');
    return [
      for (final raw in data)
        if (venueJsonMap(raw) case final map?)
          if (VenueSummary.fromJson(map) case final venue
              when venue.id.isNotEmpty && venue.isVenue)
            venue,
    ];
  }

  /// 场馆活动详情，含管理规定与公告。
  static Future<VenueEventDetail> eventDetail(String eventId) async {
    final body = await _post('event/detail', {
      'id': eventId,
    }, endpoint: 'event.detail');
    final data = venueJsonMap(body['data']);
    if (data == null) throw _schema('event.detail');
    return VenueEventDetail.fromJson(data);
  }

  /// 该场馆可预约的日期列表（`YYYY-MM-DD`）。
  static Future<List<String>> visibleDates(String eventId) async {
    final body = await _post('date/visible/searchByEvent', {
      'eventId': eventId,
    }, endpoint: 'date.visible');
    final data = venueJsonMap(body['data']);
    final dates = data?['dateList'];
    if (dates is! List) throw _schema('date.visible');
    return [
      for (final item in dates)
        if (item != null && '$item'.trim().isNotEmpty) '$item'.trim(),
    ];
  }

  /// 指定场地下各日期的可约状态，接口要求必须带 [resourceId]。
  static Future<List<VenueDateStatus>> dateStatuses({
    required String eventId,
    required String resourceId,
  }) async {
    final body = await _post('date/visible/status/search', {
      'eventId': eventId,
      'resourceId': resourceId,
    }, endpoint: 'date.status');
    final data = body['data'];
    if (data is! List) throw _schema('date.status');
    return [
      for (final raw in data)
        if (venueJsonMap(raw) case final map?)
          if (VenueDateStatus.fromJson(map) case final status
              when status.date.isNotEmpty)
            status,
    ];
  }

  /// 某天该场馆开放的场地列表与开放时间范围。
  static Future<VenueResourcePage> resources({
    required String eventId,
    required String bookDate,
  }) async {
    final body = await _post('resource/list', {
      'bookDate': bookDate,
      'eventId': eventId,
      'fuzzy': '',
      'pager': {'pageNum': 1, 'pageSize': 100},
      'propertyIds': <String>[],
      'startTime': '',
      'endTime': '',
    }, endpoint: 'resource.list');
    final data = body['data'];
    if (data is! List) throw _schema('resource.list');
    final ext = venueJsonMap(body['extdata']);
    final range = ext?['minAndMax'];
    return VenueResourcePage(
      minAndMax: range is String ? range.trim() : '',
      resources: [
        for (final raw in data)
          if (venueJsonMap(raw) case final map?)
            if (VenueResource.fromJson(map) case final resource
                when resource.id.isNotEmpty)
              resource,
      ],
    );
  }

  /// 场地详情（楼层、地址与说明），不解析联系人等个人字段。
  static Future<VenueResourceDetail> resourceDetail(String resourceId) async {
    final body = await _post('resource/detail', {
      'id': resourceId,
    }, endpoint: 'resource.detail');
    final data = venueJsonMap(body['data']);
    if (data == null) throw _schema('resource.detail');
    return VenueResourceDetail.fromJson(data);
  }

  /// 指定日期、场地的时段列表（`date/slot/searchByRes`）。
  static Future<List<VenueSlot>> slots({
    required String eventId,
    required String resourceId,
    required String bookDate,
  }) async {
    final body = await _post('date/slot/searchByRes', {
      'dateList': [bookDate],
      'eventId': eventId,
      'resourceId': resourceId,
    }, endpoint: 'date.slot');
    final data = body['data'];
    if (data is! List) throw _schema('date.slot');
    if (data.isEmpty) return const [];
    final first = venueJsonMap(data.first);
    final slotInfo = first?['slotInfo'];
    if (slotInfo is! List) throw _schema('date.slot');
    final result = <VenueSlot>[];
    for (var i = 0; i < slotInfo.length; i++) {
      final map = venueJsonMap(slotInfo[i]);
      if (map == null) continue;
      final slot = VenueSlot.fromJson(map, fallbackOrder: i + 1);
      if (slot.slotId.isNotEmpty || slot.slotName.isNotEmpty) result.add(slot);
    }
    return result;
  }

  /// 查询并合并限次规则（`limitRule`）与开放时间规则（`bookOpenRule`）。
  static Future<VenueRules> rules(String eventId) async {
    final (limitBody, openBody) = await venueWait2(
      _post('rule/instances/list', {
        'categoryCode': 'limitRule',
        'eventId': eventId,
      }, endpoint: 'rule.limit'),
      _post('rule/instances/list', {
        'categoryCode': 'bookOpenRule',
        'eventId': eventId,
      }, endpoint: 'rule.open'),
    );
    return VenueRules.parse(
      limitRules: _listOrEmpty(limitBody, 'rule.limit'),
      openRules: _listOrEmpty(openBody, 'rule.open'),
    );
  }

  /// 我的预约分页列表。
  static Future<VenueMinePage> myBookings({
    int pageNum = 1,
    int pageSize = 20,
    int? bookStatus,
  }) async {
    final body = await _post('mine/list', {
      'eventName': '',
      'bookStatus': bookStatus,
      'startDate': '',
      'endDate': '',
      'pager': {'pageNum': pageNum, 'pageSize': pageSize},
      'eventId': '',
    }, endpoint: 'mine.list');
    final data = body['data'];
    if (data is! List) throw _schema('mine.list');
    final items = <VenueMineRecord>[];
    for (final raw in data) {
      final map = venueJsonMap(raw);
      if (map == null) continue;
      final record = VenueMineRecord.fromJson(map);
      if (record.id.isNotEmpty) items.add(record);
    }
    final total = venueJsonInt(body['total']) ?? items.length;
    return VenueMinePage(
      total: total < items.length ? items.length : total,
      items: items,
    );
  }

  /// 预约详情（`mine/detail`，入参为 `bookMineId`）。
  static Future<VenueMineDetail> myBookingDetail(String bookMineId) async {
    final body = await _post('mine/detail', {
      'bookMineId': bookMineId,
    }, endpoint: 'mine.detail');
    final data = venueJsonMap(body['data']);
    if (data == null) {
      throw _schema('mine.detail', code: 'booking_detail_missing');
    }
    return VenueMineDetail.fromJson(data);
  }

  /// 提交预约（`book/afterConfirm`）。
  ///
  /// 属于写操作：会话失效时由执行器抛出非幂等过期错误，不自动重放，避免
  /// 重复下单。
  static Future<void> createBooking({
    required String eventId,
    required String resourceId,
    required String resourceName,
    required String bookDate,
    required List<VenueSlot> slots,
  }) async {
    await _post(
      'book/afterConfirm',
      {
        'eventId': eventId,
        'payAmount': 0,
        'records': [
          for (final slot in slots)
            {
              'bookDate': bookDate,
              'bookSlotId': slot.slotId,
              'bookSlot': slot.bookSlot,
              'number': 1,
              'price': (slot.price ?? 0) > 0 ? slot.price : '',
              'resourceId': resourceId,
              'slotOrder': slot.slotOrder,
              'seatIds': <String>[],
              'scheduleId': slot.scheduleId,
              'resourceName': resourceName,
            },
        ],
        'redirectUrl': '',
      },
      endpoint: 'book.afterConfirm',
      idempotent: false,
    );
  }

  /// 取消预约（`mine/cancel`）。
  ///
  /// 传入 [mineRecordIds] 时只取消选中的时段记录；不传则取消整条预约。
  /// 属于写操作，失效时不自动重放。
  static Future<void> cancelBooking({
    required String id,
    List<String>? mineRecordIds,
  }) async {
    await _post(
      'mine/cancel',
      {
        'id': id,
        if (mineRecordIds != null && mineRecordIds.isNotEmpty)
          'mineRecordIds': mineRecordIds,
      },
      endpoint: 'mine.cancel',
      idempotent: false,
    );
  }

  // ==================== 内部实现 ====================

  static Future<Map<String, dynamic>> _post(
    String path,
    Map<String, Object?> payload, {
    required String endpoint,
    bool idempotent = true,
  }) async {
    final ep = 'venue_booking.$endpoint';
    final response = await _executor.execute(
      _spec,
      () => RequestOptions(
        path: '$_apiBase/$path',
        method: 'POST',
        data: payload,
        contentType: Headers.jsonContentType,
        responseType: ResponseType.plain,
        headers: const {'Accept': 'application/json, text/plain, */*'},
      ),
      idempotent: idempotent,
    );
    requireServiceSuccess(response, endpoint: ep, service: _service);
    final raw = response.data;
    final Object? decoded;
    if (raw is String) {
      final text = raw.trim();
      if (text.isEmpty) {
        throw DiagnosticException(
          '场馆预约服务返回了空响应',
          code: 'response_empty',
          stage: 'response.decode',
          context: {'endpoint': ep, 'service': _service},
        );
      }
      try {
        decoded = jsonDecode(text);
      } on FormatException catch (error, stackTrace) {
        throw DiagnosticException(
          '场馆预约服务响应不是有效 JSON',
          code: 'response_invalid_json',
          stage: 'response.decode',
          cause: error,
          causeStackTrace: stackTrace,
          context: {'endpoint': ep, 'service': _service},
        );
      }
    } else {
      decoded = raw;
    }
    final body = venueJsonMap(decoded);
    if (body == null) throw _schema(endpoint);
    final code = '${body['status']}';
    if (code != '0') {
      portalLog(
        'response.rejected',
        fields: {'service': _service, 'endpoint': ep, 'response_code': code},
      );
      throw DiagnosticException(
        prefixedServerMessage(
          '场馆预约服务返回错误：',
          body['message'],
          fallback: '场馆预约服务返回错误，请稍后重试',
        ),
        code: 'service_rejected',
        stage: 'response.validate',
        context: {'endpoint': ep, 'service': _service, 'response_code': code},
      );
    }
    return body;
  }

  static List<dynamic> _listOrEmpty(
    Map<String, dynamic> body,
    String endpoint,
  ) {
    final data = body['data'];
    if (data == null) return const [];
    if (data is List) return data;
    throw _schema(endpoint);
  }

  static DiagnosticException _schema(
    String endpoint, {
    String code = 'response_schema_mismatch',
  }) => DiagnosticException(
    '场馆预约服务响应格式异常，请稍后重试',
    code: code,
    stage: 'response.validate',
    context: {'endpoint': 'venue_booking.$endpoint', 'service': _service},
  );
}
