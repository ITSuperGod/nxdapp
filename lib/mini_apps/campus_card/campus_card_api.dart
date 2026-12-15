import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/portal_session.dart';
import '../../core/auth/safe_message.dart';
import '../../core/auth/service_auth_spec.dart';
import '../../core/auth/session_executor.dart';
import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';
import '../../core/logging/diagnostic_error.dart';
import 'campus_card_models.dart';

/// 一卡通（校园卡）查询接口。
///
/// 走 `IcardSpec` 的 `synjones-auth` 令牌，会话建立与过期重登由统一鉴权执行器维护。
/// 卡号只作为查询参数发送给学校接口，不写入日志。
class CampusCardApi {
  CampusCardApi._();

  static final _log = AppLog.logger('campus_card.api');

  static const _cardsPath = '/berserker-app/ykt/tsm/getCampusCards';
  static const _detailPath = '/berserker-app/ykt/tsm/queryCard';
  static const _turnoverPath = '/berserker-search/search/personal/turnover';

  /// 测试时替换统一鉴权执行器。
  @visibleForTesting
  static SessionExecutor? debugExecutor;

  static Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.https(CampusHosts.icard, path, query);

  /// 查询当前账号下的校园卡列表。
  static Future<List<CampusCard>> fetchCards({PortalSession? session}) =>
      _log.operation(
        'cards.query',
        () async {
          const endpoint = 'campus_card.cards';
          final response = await _get(
            _uri(_cardsPath),
            endpoint: endpoint,
            session: session,
          );
          final decoded = _decodeBody(response, endpoint: endpoint);
          final data = _envelope(decoded, endpoint: endpoint);
          return _parse(
            () => parseCampusCards(data),
            endpoint: endpoint,
            statusCode: response.statusCode,
          );
        },
        fields: const {'service': 'icard', 'endpoint': 'campus_card.cards'},
        resultFields: (cards) => {'count': cards.length},
        successLevel: AppLogLevel.debug,
      );

  /// 查询某张卡的余额、状态与电子账户。
  static Future<CampusCardDetail> fetchCardDetail(
    String account, {
    CampusCard? fallback,
    PortalSession? session,
  }) => _log.operation(
    'card.query',
    () async {
      const endpoint = 'campus_card.detail';
      final trimmed = account.trim();
      if (trimmed.isEmpty) {
        throw const DiagnosticException(
          '缺少校园卡账号，请稍后重试',
          code: 'campus_card_account_missing',
          stage: 'campus_card.request',
          context: {
            'service': 'icard',
            'endpoint': 'campus_card.detail',
            'reason_code': 'account_missing',
          },
        );
      }
      final response = await _get(
        _uri(_detailPath, {'account': trimmed}),
        endpoint: endpoint,
        session: session,
      );
      final decoded = _decodeBody(response, endpoint: endpoint);
      final data = _envelope(decoded, endpoint: endpoint);
      final retcode = '${data['retcode'] ?? ''}'.trim();
      if (retcode.isNotEmpty && retcode != '0') {
        throw DiagnosticException(
          prefixedServerMessage(
            '校园卡查询失败：',
            data['errmsg'] ?? data['msg'],
            fallback: '校园卡查询失败，请稍后重试',
          ),
          code: 'campus_card_query_rejected',
          stage: 'campus_card.detail',
          context: {
            'service': 'icard',
            'endpoint': endpoint,
            'retcode': retcode,
          },
        );
      }
      return _parse(
        () => CampusCardDetail.fromApi(
          data,
          account: trimmed,
          fallbackName: fallback?.cardName,
          fallbackLost: fallback?.lost ?? false,
          fallbackFrozen: fallback?.frozen ?? false,
        ),
        endpoint: endpoint,
        statusCode: response.statusCode,
      );
    },
    fields: const {'service': 'icard', 'endpoint': 'campus_card.detail'},
    resultFields: (detail) => {'sub_account_count': detail.subAccounts.length},
    successLevel: AppLogLevel.debug,
  );

  /// 分页查询个人消费流水。
  static Future<CampusTurnoverPage> fetchTurnover({
    required String account,
    int current = 1,
    int size = 20,
    PortalSession? session,
  }) => _log.operation(
    'turnover.query',
    () async {
      const endpoint = 'campus_card.turnover';
      final trimmed = account.trim();
      if (trimmed.isEmpty) {
        throw const DiagnosticException(
          '缺少校园卡账号，请稍后重试',
          code: 'campus_card_account_missing',
          stage: 'campus_card.request',
          context: {
            'service': 'icard',
            'endpoint': 'campus_card.turnover',
            'reason_code': 'account_missing',
          },
        );
      }
      final page = current < 1 ? 1 : current;
      final pageSize = size < 1 ? 20 : size;
      final response = await _get(
        _uri(_turnoverPath, {
          'size': '$pageSize',
          'current': '$page',
          'account': trimmed,
          'type': '2',
        }),
        endpoint: endpoint,
        session: session,
      );
      final decoded = _decodeBody(response, endpoint: endpoint);
      final data = _envelope(decoded, endpoint: endpoint);
      return _parse(
        () => CampusTurnoverPage.fromApi(
          data,
          requestedCurrent: page,
          requestedSize: pageSize,
        ),
        endpoint: endpoint,
        statusCode: response.statusCode,
      );
    },
    fields: {
      'service': 'icard',
      'endpoint': 'campus_card.turnover',
      'current': current,
      'size': size,
    },
    resultFields: (page) => {
      'count': page.records.length,
      'total': page.total,
      'pages': page.pages,
    },
    successLevel: AppLogLevel.debug,
  );

  static Future<Response<dynamic>> _get(
    Uri url, {
    required String endpoint,
    PortalSession? session,
  }) async {
    final response =
        await (debugExecutor ?? (session ?? PortalSession.instance).executor)
            .execute(
              const IcardSpec(),
              () => RequestOptions(
                path: url.toString(),
                method: 'GET',
                responseType: ResponseType.plain,
                headers: const {'Accept': 'application/json, text/plain, */*'},
              ),
              idempotent: true,
            );
    requireServiceSuccess(response, endpoint: endpoint, service: 'icard');
    return response;
  }

  static Map<String, dynamic> _decodeBody(
    Response<dynamic> response, {
    required String endpoint,
  }) {
    final raw = response.data;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String) {
      var text = raw;
      if (text.startsWith('\uFEFF')) text = text.substring(1);
      try {
        final decoded = jsonDecode(text.trim());
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } on FormatException catch (error, stackTrace) {
        Error.throwWithStackTrace(
          DiagnosticException(
            '一卡通接口返回了无法解析的内容，请稍后重试',
            code: 'icard_json_invalid',
            stage: 'icard.decode',
            cause: error,
            causeStackTrace: stackTrace,
            context: {
              'service': 'icard',
              'endpoint': endpoint,
              'status_code': response.statusCode,
            },
          ),
          stackTrace,
        );
      }
    }
    throw DiagnosticException(
      '一卡通接口返回了无法识别的内容，请稍后重试',
      code: 'icard_response_not_object',
      stage: 'icard.decode',
      context: {
        'service': 'icard',
        'endpoint': endpoint,
        'status_code': response.statusCode,
        'response_type': raw.runtimeType.toString(),
      },
    );
  }

  static Map<String, dynamic> _envelope(
    Map<String, dynamic> body, {
    required String endpoint,
  }) {
    final code = body['code'];
    if ('${code ?? ''}'.trim() != '200') {
      final safeCode = code is num || code is String
          ? code
          : code.runtimeType.toString();
      _log.warning(
        'response.rejected',
        fields: {
          'service': 'icard',
          'endpoint': endpoint,
          'response_code': safeCode,
          'reason_code': 'icard_response_rejected',
        },
      );
      throw DiagnosticException(
        prefixedServerMessage(
          '一卡通接口返回错误：',
          body['msg'] ?? body['message'],
          fallback: '一卡通接口返回错误，请稍后重试',
        ),
        code: 'icard_response_rejected',
        stage: 'icard.response',
        context: {
          'service': 'icard',
          'endpoint': endpoint,
          'response_code': safeCode,
        },
      );
    }
    final data = body['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    throw DiagnosticException(
      '一卡通接口缺少数据区，请稍后重试',
      code: 'icard_response_schema',
      stage: 'icard.response',
      context: {
        'service': 'icard',
        'endpoint': endpoint,
        'data_type': data.runtimeType.toString(),
      },
    );
  }

  static T _parse<T>(
    T Function() parser, {
    required String endpoint,
    required int? statusCode,
  }) {
    try {
      return parser();
    } on FormatException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        DiagnosticException(
          '一卡通接口返回的数据格式异常，请稍后重试',
          code: 'icard_response_schema',
          stage: 'icard.validate',
          cause: error,
          causeStackTrace: stackTrace,
          context: {
            'service': 'icard',
            'endpoint': endpoint,
            'status_code': statusCode,
          },
        ),
        stackTrace,
      );
    }
  }
}
