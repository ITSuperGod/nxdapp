import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/portal_http.dart' show portalLog;
import '../../core/auth/portal_session.dart';
import '../../core/auth/safe_message.dart';
import '../../core/auth/service_auth_spec.dart';
import '../../core/auth/session_executor.dart';
import '../../core/config/campus_config.dart';
import '../../core/logging/diagnostic_error.dart';
import 'credit_categories_models.dart';

/// 教务学业监测统计（byshapp）的学分分类接口。
///
/// 先读本人基本信息拿到当前培养方案 `PYFADM`，再按方案查询学分要求树；
/// 会话建立与失效重登由统一鉴权执行器维护。
class CreditCategoriesApi {
  CreditCategoriesApi._();

  static final _base = 'https://${CampusHosts.jwxt}';
  static final Uri _indexUrl = Uri.parse(
    '$_base/jwapp/sys/byshapp/*default/index.do?EMAP_LANG=zh',
  );
  static final Uri _planInfoUrl = Uri.parse(
    '$_base/jwapp/sys/byshapp/api/grbg/queryXsjbxx.do',
  );
  static final Uri _categoriesUrl = Uri.parse(
    '$_base/jwapp/sys/byshapp/api/grbg/queryXyzhbx.do',
  );

  static final _spec = JwxtAppSpec(
    appId: 'byshapp',
    indexUrl: _indexUrl.toString(),
    refererUrl: _indexUrl.toString(),
  );

  /// 测试时替换统一鉴权执行器。
  @visibleForTesting
  static SessionExecutor? debugExecutor;

  static Future<CreditCategoriesOverview> fetch() async {
    final planDatas = await _post(
      _planInfoUrl,
      endpoint: 'credit_categories.plan',
      body: '',
    );
    final plan = _extractPlan(planDatas);
    final planId = (plan['PYFADM'] ?? '').toString().trim();
    if (planId.isEmpty) {
      throw const DiagnosticException(
        '学业监测响应缺少本人培养方案',
        code: 'response_plan_missing',
        stage: 'response.validate',
        context: {'endpoint': 'credit_categories.plan', 'service': 'jwxt'},
      );
    }
    final datas = await _post(
      _categoriesUrl,
      endpoint: 'credit_categories.categories',
      body: 'PYFADM=${Uri.encodeComponent(planId)}&SCLX=04',
    );
    try {
      return CreditCategoriesOverview.fromApi(
        planInfo: plan,
        datas: datas,
        fetchedAt: DateTime.now(),
      );
    } on FormatException catch (error, stackTrace) {
      throw DiagnosticException(
        '学业监测响应缺少学分要求数据',
        code: 'response_schema_mismatch',
        stage: 'response.validate',
        cause: error,
        causeStackTrace: stackTrace,
        context: {
          'endpoint': 'credit_categories.categories',
          'service': 'jwxt',
        },
      );
    }
  }

  static Map<String, dynamic> _extractPlan(Map<String, dynamic> datas) {
    final info = datas['queryXsjbxx'];
    final plans = info is Map ? info['faArr'] : null;
    if (plans is List) {
      for (final item in plans) {
        if (item is Map) {
          final plan = Map<String, dynamic>.from(item);
          if ((plan['PYFADM'] ?? '').toString().trim().isNotEmpty) {
            return plan;
          }
        }
      }
    }
    throw const DiagnosticException(
      '学业监测响应缺少本人培养方案',
      code: 'response_plan_missing',
      stage: 'response.validate',
      context: {'endpoint': 'credit_categories.plan', 'service': 'jwxt'},
    );
  }

  static Future<Map<String, dynamic>> _post(
    Uri url, {
    required String endpoint,
    required String body,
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
          '学业监测响应不是对象',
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
            '学业监测接口返回错误：',
            decoded['msg'],
            fallback: '学业监测接口返回错误，请稍后重试',
          ),
          code: 'service_rejected',
          stage: 'response.validate',
          context: {...context, 'response_code': code},
        );
      }
      final datas = decoded['datas'];
      if (datas is! Map) {
        throw DiagnosticException(
          '学业监测响应缺少数据区',
          code: 'response_schema_mismatch',
          stage: 'response.validate',
          context: context,
        );
      }
      return Map<String, dynamic>.from(datas);
    } on FormatException catch (error, stackTrace) {
      throw DiagnosticException(
        '学业监测响应不是有效 JSON',
        code: 'response_invalid_json',
        stage: 'response.decode',
        cause: error,
        causeStackTrace: stackTrace,
        context: context,
      );
    }
  }
}
