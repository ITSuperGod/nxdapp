import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/auth/portal_credential_store.dart';
import '../../../core/auth/portal_credentials.dart';
import '../../../core/auth/portal_session.dart';
import '../../../core/logging/app_log.dart';
import '../../../mini_apps/registry.dart';

/// 完成本机绑定变更后，通过注册表通知首页、工具箱及各模块。
class PortalBindingActions {
  PortalBindingActions._({
    required this._saveCredential,
    required this._deleteCredential,
    required this._clearSession,
    required this._notifyApps,
  });

  /// 注入本地替身，验证凭据、会话与通知的顺序而不连接学校。
  @visibleForTesting
  factory PortalBindingActions.forTesting({
    required Future<void> Function(PortalCredentials) saveCredential,
    required Future<void> Function() deleteCredential,
    required Future<void> Function(bool) clearSession,
    required Future<bool> Function({required bool bound}) notifyApps,
  }) => PortalBindingActions._(
    saveCredential: saveCredential,
    deleteCredential: deleteCredential,
    clearSession: clearSession,
    notifyApps: notifyApps,
  );

  static final instance = PortalBindingActions._(
    saveCredential: PortalCredentialStore.save,
    deleteCredential: PortalCredentialStore.delete,
    clearSession: (includeWebView) =>
        PortalSession.instance.clear(includeWebView: includeWebView),
    notifyApps: appRegistry.notifyPortalBindingChanged,
  );
  static final _log = AppLog.logger('shell.profile.portal_binding');

  final Future<void> Function(PortalCredentials) _saveCredential;
  final Future<void> Function() _deleteCredential;
  final Future<void> Function(bool) _clearSession;
  final Future<bool> Function({required bool bound}) _notifyApps;
  Future<void> _pending = Future.value();

  Future<T> _serialize<T>(Future<T> Function() action) {
    final result = _pending.then((_) => action());
    _pending = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// 注册和重新绑定共用收尾；等待各模块刷新完成后再返回，便于登录页反馈同步结果。
  /// 通知发生在凭据保存且旧会话清理之后，不依赖任何页面仍然挂载。
  Future<bool> bind(PortalCredentials credentials) => _serialize(() {
    var stage = 'binding.save';
    return _log.operation(
      'bind',
      () async {
        await _saveCredential(credentials);
        stage = 'binding.clear_session';
        await _clearSession(false);
        stage = 'binding.notify';
        final completed =
            await Future<bool>.sync(() => _notifyApps(bound: true)).then(
              (value) => value,
              onError: (Object error, StackTrace stackTrace) {
                _log.warning(
                  'reload.failed',
                  error: error,
                  stackTrace: stackTrace,
                );
                return false;
              },
            );
        if (!completed) {
          _log.warning(
            'reload.partial_failure',
            fields: {
              'reason_code': 'binding_modules_incomplete',
              'outcome': 'partial_failure',
            },
          );
        }
        return completed;
      },
      errorFields: (_) => {'stage': stage},
      resultFields: (completed) => {
        'outcome': completed ? 'success' : 'partial_failure',
        'details': {'credential_saved': true, 'refresh_completed': completed},
      },
    );
  });

  /// 解绑后等待所有模块处理完成；返回 false 表示存在未完成的刷新或清理。
  Future<bool> unbind() => _serialize(() {
    var stage = 'binding.delete';
    return _log.operation(
      'unbind',
      () async {
        await _deleteCredential();
        stage = 'binding.clear_session';
        await _clearSession(true);
        stage = 'binding.notify';
        final completed =
            await Future<bool>.sync(() => _notifyApps(bound: false)).then(
              (value) => value,
              onError: (Object error, StackTrace stackTrace) {
                _log.warning(
                  'reload.failed',
                  error: error,
                  stackTrace: stackTrace,
                );
                return false;
              },
            );
        if (!completed) {
          _log.warning(
            'reload.partial_failure',
            fields: {
              'reason_code': 'binding_modules_incomplete',
              'outcome': 'partial_failure',
            },
          );
        }
        return completed;
      },
      errorFields: (_) => {'stage': stage},
      resultFields: (completed) => {
        'outcome': completed ? 'success' : 'partial_failure',
      },
    );
  });
}
