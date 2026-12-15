/// 学分数值的统一解析与展示格式，供学分分类与培养计划等模块共用。
library;

/// 格式化学分值，不做四舍五入（与成绩页口径一致）。
String formatCreditValue(double value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  final truncated = (value * 100 + 1e-9).truncateToDouble() / 100;
  return truncated.toStringAsFixed(2);
}

/// 解析接口里的学分字段：兼容数字与数字字符串，空值或非有限值返回 null。
double? parseCreditValue(Object? raw) {
  if (raw == null) return null;
  final value = raw is num
      ? raw.toDouble()
      : double.tryParse(raw.toString().trim());
  if (value == null || !value.isFinite) return null;
  return value;
}
