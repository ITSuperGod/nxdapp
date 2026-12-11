/// 统一门户的学号密码凭据，只保存在本机安全存储中。
///
/// 与旧的通行密钥不同，这里的密码是明文内存对象，落盘由
/// `PortalCredentialStore` 交给 Android Keystore / iOS Keychain 加密。任何
/// 日志、异常或界面都不得输出 [password]。
class PortalCredentials {
  const PortalCredentials({
    required this.studentId,
    required this.password,
    required this.savedAt,
  });

  /// 学号（门户用户名）。
  final String studentId;

  /// 门户登录密码。
  final String password;

  /// 最后一次成功登录（或重新验证）的时间。
  final DateTime savedAt;

  /// 学号只接受 6–20 位数字，与旧版通行密钥解出的学号规则一致。
  static bool isValidStudentId(String value) =>
      RegExp(r'^\d{6,20}$').hasMatch(value.trim());

  /// 宽容解析；字段缺失或类型不对时返回 null。
  static PortalCredentials? tryParse(Object? value) {
    if (value is! Map) return null;
    final studentId = value['studentId'];
    final password = value['password'];
    if (studentId is! String || password is! String) return null;
    if (!isValidStudentId(studentId) || password.isEmpty) return null;
    return PortalCredentials(
      studentId: studentId.trim(),
      password: password,
      savedAt:
          DateTime.tryParse('${value['savedAt'] ?? ''}') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  /// 只用于本机安全存储；调用方不得把它写进普通文件或日志。
  Map<String, Object?> toJson() => {
    'studentId': studentId,
    'password': password,
    'savedAt': savedAt.toIso8601String(),
  };

  /// 便于测试和诊断，绝不包含密码。
  @override
  String toString() => 'PortalCredentials(studentId: $studentId)';
}
