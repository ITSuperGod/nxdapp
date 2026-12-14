import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show BuildContext;

import '../app_directories.dart';
import '../logging/app_log.dart';

/// 当前隐私政策的版本号。
///
/// `PRIVACY.md` 的收集范围、用途或接收方变化时递增，已有的同意记录随之失效，
/// 应用会重新询问一次。
const int kPrivacyPolicyVersion = 5;

/// 用户对隐私政策的选择。
enum PrivacyDecision {
  /// 还没有选择，或同意的是旧版政策。课表分享不可用。
  undecided,

  /// 已同意：课表分享可用。
  accepted,

  /// 已拒绝：课表分享不可用。
  declined,
}

/// 隐私政策同意状态的存取。
///
/// 全局单例，状态变化时通知监听者。选择存在应用支持目录的 `settings/` 下，
/// 数据不敏感，不占安全存储。存储不可用时（widget 测试没有平台通道）退化为
/// 只在内存中保存。
class PrivacyConsent extends ValueNotifier<PrivacyDecision> {
  PrivacyConsent({Future<Directory?> Function()? directory})
    : _directory = directory ?? _supportDirectory,
      super(PrivacyDecision.undecided);

  static final instance = PrivacyConsent();

  /// 打开完整隐私政策页，由壳在启动时登记（core 不能依赖 shell）。
  /// 为空时弹窗不显示「查看完整隐私政策」。
  static void Function(BuildContext context)? openPolicy;

  /// 首次或政策升级时的隐私同意弹窗是否待展示或正在展示，用于推迟更新检查与公告浮层。
  static final ValueNotifier<bool> dialogPending = ValueNotifier<bool>(false);

  static final _log = AppLog.logger('core.privacy_consent');
  static const _consentFile = 'privacy_consent';

  final Future<Directory?> Function() _directory;
  Future<void>? _loading;

  static Future<Directory?> _supportDirectory() async {
    try {
      final base = await AppDirectories.applicationSupport();
      final dir = Directory('${base.path}${Platform.pathSeparator}settings');
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    } catch (error, stackTrace) {
      _log.debug(
        'storage.unavailable',
        fields: {'error_type': error.runtimeType.toString()},
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    }
  }

  Future<File?> _file(String name) async {
    final dir = await _directory();
    return dir == null
        ? null
        : File('${dir.path}${Platform.pathSeparator}$name');
  }

  /// 是否已同意当前版本的隐私政策。
  bool get accepted => value == PrivacyDecision.accepted;

  /// 冷启动读一次本地记录；重复调用共用同一次读取。
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final file = await _file(_consentFile);
    if (file == null || !await file.exists()) return;
    try {
      final json = jsonDecode(await file.readAsString());
      if (json is! Map || json['version'] != kPrivacyPolicyVersion) return;
      value = switch (json['decision']) {
        'accepted' => PrivacyDecision.accepted,
        'declined' => PrivacyDecision.declined,
        _ => PrivacyDecision.undecided,
      };
    } catch (error, stackTrace) {
      _log.warning('load_failed', error: error, stackTrace: stackTrace);
      // 记录损坏就当没选过，下次启动重新询问。
    }
  }

  /// 记录选择并落盘。界面先变，写盘失败不回滚。
  Future<void> set(PrivacyDecision decision) async {
    if (decision == value) return;
    value = decision;
    _log.info('decision.changed', fields: {'decision': decision.name});
    final file = await _file(_consentFile);
    if (file == null) return;
    try {
      await file.writeAsString(
        jsonEncode({
          'version': kPrivacyPolicyVersion,
          'decision': decision.name,
        }),
        flush: true,
      );
    } catch (error, stackTrace) {
      _log.warning('save_failed', error: error, stackTrace: stackTrace);
    }
  }
}
