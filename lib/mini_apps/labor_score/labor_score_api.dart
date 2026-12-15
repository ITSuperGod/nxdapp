import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/portal_exceptions.dart';
import '../../core/auth/portal_session.dart';
import '../../core/auth/service_auth_spec.dart';
import '../../core/auth/session_executor.dart';
import '../../core/config/campus_config.dart';
import '../../core/html_table.dart';
import '../../core/logging/app_log.dart';
import '../../core/logging/diagnostic_error.dart';
import '../../core/refresh/silent_refresh.dart';
import 'labor_score_models.dart';

/// 劳动教育平台：HTML 页面，没有 JSON 接口。
///
/// 除官方核算、生活/服务实时统计与专业劳动汇总外，还从页面里找出本人的
/// 积分变动记录和生活/服务活动明细链接并分别抓取。明细属于附加分项，缺失
/// 链接或页面异常时只降级该分项，不影响总积分与其余内容。
class LaborScoreApi {
  LaborScoreApi._();
  static final _log = AppLog.logger('labor_score.api');

  static final _base = 'https://${CampusHosts.labor}';
  static final Uri _resultPage = Uri.parse('$_base/ResultManage/StudentResult');
  static final Uri _lifePage = Uri.parse(
    '$_base/Activity/StudentJiFen/Index?pc=生活',
  );
  static final Uri _servicePage = Uri.parse(
    '$_base/Activity/StudentJiFen/Index?pc=服务',
  );
  static final Uri _majorPage = Uri.parse(
    '$_base/ResultManage/ZYLDScoreHZ/Index4DefaultGrades',
  );

  static const _resultTable = 'ResultManage_StudentResult_Index_table';
  static const _jifenTable = 'c_app_page_index_StudentJiFen_table';
  static const _jifenDetailTable = 'Activity_StudentJiFen_JiFenDetail_table';
  static const _majorTable = 'ResultManage_ZYLDScoreHZ_Index_table';

  /// 测试时替换统一鉴权执行器。
  @visibleForTesting
  static SessionExecutor? debugExecutor;

  static Future<LaborScore> fetch() async {
    final resultPage = await _fetchPage(
      _resultPage,
      _resultTable,
      endpoint: 'labor_score.summary',
    );
    final pages = await Future.wait([
      _optionalPage(_lifePage, _jifenTable, endpoint: 'labor_score.life'),
      _optionalPage(_servicePage, _jifenTable, endpoint: 'labor_score.service'),
      _optionalPage(_majorPage, _majorTable, endpoint: 'labor_score.major'),
    ]);
    final lifePage = pages[0];
    final servicePage = pages[1];
    final majorPage = pages[2];

    // 明细链接来自页面本身（含 StudentUserID 等平台生成的参数），这里只沿页面
    // 给出的站内链接抓取，不自行拼接，也不把链接里的标识写入模型或缓存。
    final lifeDetail = _fetchActivities(
      lifePage,
      _lifePage,
      'labor_score.life_detail',
    );
    final serviceDetail = _fetchActivities(
      servicePage,
      _servicePage,
      'labor_score.service_detail',
    );
    final changeLog = _fetchChangeLog(resultPage, 'labor_score.change_log');
    // 明细并发抓取；先挂错误观察，避免先失败的分项在 await 前成为未处理异常。
    _observe(lifeDetail);
    _observe(serviceDetail);
    _observe(changeLog);
    final lifeActivities = await lifeDetail;
    final serviceActivities = await serviceDetail;
    final changeLogRows = await changeLog;

    return LaborScore.fromRows(
      result: _rows(resultPage.table),
      life: lifePage == null ? null : _rows(lifePage.table),
      service: servicePage == null ? null : _rows(servicePage.table),
      major: majorPage == null ? null : _rows(majorPage.table),
      fetchedAt: DateTime.now(),
      lifeActivities: lifeActivities,
      serviceActivities: serviceActivities,
      changeLog: changeLogRows,
    );
  }

  static List<Map<String, String>> _rows(HtmlTable table) =>
      table.rows.map((row) => row.values).toList();

  /// 只观察 Future 的完成与错误，不改变原 Future 的结果。
  static void _observe<T>(Future<T> future) {
    unawaited(future.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
  }

  static Future<List<LaborActivity>?> _fetchActivities(
    _Page? summary,
    Uri summaryPage,
    String endpoint,
  ) async {
    if (summary == null) return null;
    final href = summary.table.firstHrefMatching('JiFenDetail');
    final uri = _resolveLaborHref(summaryPage, href);
    if (uri == null) return null;
    return _optionalDetail(
      uri,
      _jifenDetailTable,
      endpoint: endpoint,
      parse: (table) => [
        for (final row in table.rows)
          LaborActivity.fromRow(row.values, hidden: _rowHidden(row)),
      ],
    );
  }

  static Future<List<LaborChangeLog>?> _fetchChangeLog(
    _Page result,
    String endpoint,
  ) async {
    final href = result.table.firstHrefMatching('ChangeLogList');
    final uri = _resolveLaborHref(_resultPage, href);
    if (uri == null) return null;
    return _optionalDetail(
      uri,
      _resultTable,
      endpoint: endpoint,
      parse: (table) => [
        for (final row in table.rows) LaborChangeLog.fromRow(row.values),
      ],
    );
  }

  static Map<String, String> _rowHidden(HtmlTableRow row) => {
    for (final cell in row.cells) ...cell.data,
  };

  /// 将页面里给出的链接解析为同站点、同协议的绝对地址；其余链接忽略。
  static Uri? _resolveLaborHref(Uri page, String? href) {
    final raw = href?.trim() ?? '';
    if (raw.isEmpty) return null;
    final parsed = Uri.tryParse(raw);
    if (parsed == null) return null;
    final resolved = page.resolveUri(parsed);
    if (resolved.scheme != page.scheme) return null;
    if (resolved.host.toLowerCase() != page.host.toLowerCase()) return null;
    return resolved;
  }

  /// 校验 HTTP 状态后解析目标表格，缺失表格保留为解析异常。
  static Future<_Page> _fetchPage(
    Uri page,
    String tableId, {
    required String endpoint,
  }) async {
    final response = await (debugExecutor ?? PortalSession.instance.executor)
        .execute(
          const LaborSpec(),
          () => RequestOptions(
            path: page.toString(),
            responseType: ResponseType.plain,
            headers: {'Accept': 'text/html,application/xhtml+xml'},
            extra: {'authTableId': tableId},
          ),
          idempotent: true,
        );
    requireServiceSuccess(response, endpoint: endpoint, service: 'labor');
    final body = '${response.data ?? ''}';
    final table = parseHtmlTableDetailed(body, tableId);
    if (table != null) return _Page(table);
    throw DiagnosticException(
      '劳动积分页面缺少目标表格',
      code: 'response_table_missing',
      stage: 'response.parse',
      context: {'endpoint': endpoint, 'service': 'labor'},
    );
  }

  static Future<_Page?> _optionalPage(
    Uri page,
    String tableId, {
    required String endpoint,
  }) async {
    try {
      return await _fetchPage(page, tableId, endpoint: endpoint);
    } on PortalLoginError catch (error, stackTrace) {
      if (error.code == 'session_generation_changed') rethrow;
      _degradeSection(endpoint, error, stackTrace);
      return null;
    } on DiagnosticException catch (error, stackTrace) {
      _degradeIfOptional(endpoint, error, stackTrace);
      return null;
    } on FormatException catch (error, stackTrace) {
      _degradeSection(endpoint, error, stackTrace);
      return null;
    }
  }

  static Future<T?> _optionalDetail<T>(
    Uri page,
    String tableId, {
    required String endpoint,
    required T Function(HtmlTable table) parse,
  }) async {
    try {
      final result = await _fetchPage(page, tableId, endpoint: endpoint);
      return parse(result.table);
    } on PortalLoginError catch (error, stackTrace) {
      if (error.code == 'session_generation_changed') rethrow;
      _degradeSection(endpoint, error, stackTrace);
      return null;
    } on DiagnosticException catch (error, stackTrace) {
      _degradeIfOptional(endpoint, error, stackTrace);
      return null;
    } on FormatException catch (error, stackTrace) {
      _degradeSection(endpoint, error, stackTrace);
      return null;
    }
  }

  static void _degradeIfOptional(
    String endpoint,
    DiagnosticException error,
    StackTrace stackTrace,
  ) {
    final status = error.context['status_code'];
    final serverError =
        error.code == 'http_status_rejected' && status is int && status >= 500;
    if (!serverError && error.code != 'response_table_missing') throw error;
    _degradeSection(endpoint, error, stackTrace);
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
}

class _Page {
  const _Page(this.table);

  final HtmlTable table;
}
