import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/portal_exceptions.dart';
import '../../core/auth/portal_http.dart' show portalLog;
import '../../core/auth/portal_session.dart';
import '../../core/auth/safe_message.dart';
import '../../core/auth/service_auth_spec.dart';
import '../../core/auth/session_executor.dart';
import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';
import '../../core/logging/diagnostic_error.dart';
import '../../core/refresh/silent_refresh.dart';
import 'academic_plan_models.dart';

/// 教务「培养计划」接口：个人方案 + 方案详情 + 课组/计划课程。
///
/// 只展示登录后教务绑定到本人的方案（`grpyfacx`），不做全校方案查询。
/// 方案详情（`qxpyfacx`）与课组（`kzcx`）是补充信息，读取失败只降级这两块，
/// 计划课程（`kzkccx`）是页面主体之一，失败则整体失败以便重试。
class AcademicPlanApi {
  AcademicPlanApi._();

  static final _log = AppLog.logger('academic_plan.api');

  static final _base = 'https://${CampusHosts.jwxt}';
  static final Uri _indexUrl = Uri.parse(
    '$_base/jwapp/sys/xsfacx/*default/index.do?EMAP_LANG=zh',
  );
  static final Uri _personalUrl = Uri.parse(
    '$_base/jwapp/sys/xsfacx/modules/pyfacxepg/grpyfacx.do',
  );
  static final Uri _detailUrl = Uri.parse(
    '$_base/jwapp/sys/jwpubapp/modules/pyfa/qxpyfacx.do',
  );
  static final Uri _groupUrl = Uri.parse(
    '$_base/jwapp/sys/jwpubapp/modules/pyfa/kzcx.do',
  );
  static final Uri _coursesUrl = Uri.parse(
    '$_base/jwapp/sys/jwpubapp/modules/pyfa/kzkccx.do',
  );

  static final _spec = JwxtAppSpec(
    appId: 'xsfacx',
    indexUrl: _indexUrl.toString(),
    refererUrl: _indexUrl.toString(),
  );

  /// 测试时替换统一鉴权执行器。
  @visibleForTesting
  static SessionExecutor? debugExecutor;

  static Future<AcademicPlan> fetch() async {
    final personalDatas = await _post(
      _personalUrl,
      endpoint: 'academic_plan.personal',
      body: '',
    );
    final personal = _extractPersonalPlan(personalDatas);
    final planId = (personal['PYFADM'] ?? '').toString().trim();
    if (planId.isEmpty) {
      throw const DiagnosticException(
        '教务未返回本人培养方案',
        code: 'response_plan_missing',
        stage: 'response.validate',
        context: {'endpoint': 'academic_plan.personal', 'service': 'jwxt'},
      );
    }
    final encodedPlan = 'PYFADM=${Uri.encodeComponent(planId)}';
    final detailFuture = _optionalRows(
      _detailUrl,
      section: 'qxpyfacx',
      endpoint: 'academic_plan.detail',
      body: encodedPlan,
    );
    final groupsFuture = _optionalRows(
      _groupUrl,
      section: 'kzcx',
      endpoint: 'academic_plan.groups',
      body: encodedPlan,
    );
    // 课程请求期间可选请求可能先失败；先挂错误观察，避免未等待的 Future
    // 被当作未处理异步异常，真正的错误仍在后面 await 处原样抛出。
    _observe(detailFuture);
    _observe(groupsFuture);
    final coursesDatas = await _post(
      _coursesUrl,
      endpoint: 'academic_plan.courses',
      body: encodedPlan,
      section: 'kzkccx',
    );
    final rows = _rowsOf(
      coursesDatas,
      section: 'kzkccx',
      endpoint: 'academic_plan.courses',
    );
    final courses = [
      for (final row in rows) Map<String, dynamic>.from(row as Map),
    ];
    final detailRows = await detailFuture;
    final detail = detailRows == null || detailRows.isEmpty
        ? null
        : detailRows.first;
    final groups = await groupsFuture ?? const <Map<String, dynamic>>[];
    try {
      return AcademicPlan.fromApi(
        personal: personal,
        detail: detail,
        courses: courses,
        groups: groups,
        fetchedAt: DateTime.now(),
      );
    } on FormatException catch (error, stackTrace) {
      throw DiagnosticException(
        '培养计划响应缺少方案信息',
        code: 'response_schema_mismatch',
        stage: 'response.validate',
        cause: error,
        causeStackTrace: stackTrace,
        context: {'endpoint': 'academic_plan.personal', 'service': 'jwxt'},
      );
    }
  }

  static Map<String, dynamic> _extractPersonalPlan(Map<String, dynamic> datas) {
    final section = datas['grpyfacx'];
    final rows = section is Map ? section['rows'] : null;
    if (rows is List) {
      for (final row in rows) {
        if (row is Map) {
          final plan = Map<String, dynamic>.from(row);
          if ((plan['PYFADM'] ?? '').toString().trim().isNotEmpty) {
            return plan;
          }
        }
      }
    }
    throw const DiagnosticException(
      '教务未返回本人培养方案',
      code: 'response_plan_missing',
      stage: 'response.validate',
      context: {'endpoint': 'academic_plan.personal', 'service': 'jwxt'},
    );
  }

  /// 只观察 Future 的完成与错误，不改变原 Future 的结果。
  static void _observe<T>(Future<T> future) {
    unawaited(future.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
  }

  static Future<List<Map<String, dynamic>>?> _optionalRows(
    Uri url, {
    required String section,
    required String endpoint,
    required String body,
  }) async {
    try {
      final datas = await _post(
        url,
        endpoint: endpoint,
        body: body,
        section: section,
      );
      final rows = _rowsOf(datas, section: section, endpoint: endpoint);
      return [
        for (final row in rows)
          if (row is Map) Map<String, dynamic>.from(row),
      ];
    } on PortalLoginError catch (error, stackTrace) {
      if (error.code == 'session_generation_changed') rethrow;
      _degradeSection(endpoint, error, stackTrace);
      return null;
    } on DiagnosticException catch (error, stackTrace) {
      final status = error.context['status_code'];
      final serverError =
          error.code == 'http_status_rejected' &&
          status is int &&
          status >= 500;
      if (!serverError &&
          error.code != 'response_rows_missing' &&
          error.code != 'response_schema_mismatch') {
        rethrow;
      }
      _degradeSection(endpoint, error, stackTrace);
      return null;
    } on FormatException catch (error, stackTrace) {
      _degradeSection(endpoint, error, stackTrace);
      return null;
    }
  }

  static void _degradeSection(
    String endpoint,
    Object error,
    StackTrace stackTrace,
  ) {
    SilentRefresh.degradeCurrent(reason: 'optional_section_unavailable');
    _log.warning(
      'section.unavailable',
      fields: {'endpoint': endpoint, 'outcome': 'degraded'},
      error: error,
      stackTrace: stackTrace,
    );
  }

  static List<dynamic> _rowsOf(
    Map<String, dynamic> datas, {
    required String section,
    required String endpoint,
  }) {
    final value = datas[section];
    final rows = value is Map ? value['rows'] : null;
    if (rows is! List) {
      throw DiagnosticException(
        '培养计划响应缺少数据列表',
        code: 'response_rows_missing',
        stage: 'response.validate',
        context: {'endpoint': endpoint, 'service': 'jwxt'},
      );
    }
    return rows;
  }

  static Future<Map<String, dynamic>> _post(
    Uri url, {
    required String endpoint,
    required String body,
    String? section,
  }) async {
    final response = await (debugExecutor ?? PortalSession.instance.executor)
        .execute(
          _spec,
          () => RequestOptions(
            path: url.toString(),
            method: 'POST',
            data: body,
            contentType: 'application/x-www-form-urlencoded; charset=UTF-8',
            responseType: ResponseType.plain,
            headers: {
              'Accept': 'application/json, text/javascript, */*; q=0.01',
              'X-Requested-With': 'XMLHttpRequest',
              'Origin': _base,
            },
          ),
          idempotent: true,
        );
    requireServiceSuccess(response, endpoint: endpoint, service: 'jwxt');
    final raw = response.data;
    final context = {'endpoint': endpoint, 'service': 'jwxt'};
    try {
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! Map<String, dynamic>) {
        throw DiagnosticException(
          '培养计划响应不是对象',
          code: 'response_schema_mismatch',
          stage: 'response.validate',
          context: context,
        );
      }
      final code = '${decoded['code'] ?? ''}';
      if (code.isNotEmpty && code != '0') {
        portalLog(
          'response.rejected',
          fields: {'service': 'jwxt', 'response_code': code},
        );
        throw DiagnosticException(
          prefixedServerMessage(
            '培养计划接口返回错误：',
            decoded['msg'],
            fallback: '培养计划接口返回错误，请稍后重试',
          ),
          code: 'service_rejected',
          stage: 'response.validate',
          context: {...context, 'response_code': code},
        );
      }
      final datas = decoded['datas'];
      if (datas is! Map) {
        throw DiagnosticException(
          '培养计划响应缺少数据区',
          code: 'response_schema_mismatch',
          stage: 'response.validate',
          context: context,
        );
      }
      final result = Map<String, dynamic>.from(datas);
      // 调用方显式声明 section 时顺手校验字段是否存在，避免把缺失当成空列表。
      if (section != null && result[section] is! Map) {
        throw DiagnosticException(
          '培养计划响应缺少数据列表',
          code: 'response_rows_missing',
          stage: 'response.validate',
          context: context,
        );
      }
      return result;
    } on FormatException catch (error, stackTrace) {
      throw DiagnosticException(
        '培养计划响应不是有效 JSON',
        code: 'response_invalid_json',
        stage: 'response.decode',
        cause: error,
        causeStackTrace: stackTrace,
        context: context,
      );
    }
  }
}
