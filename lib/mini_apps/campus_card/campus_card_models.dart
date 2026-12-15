/// 一卡通（校园卡）的数据模型与纯解析函数。
///
/// 所有金额都按接口返回的「分」保存为整数，展示时再换算成元。
library;

/// 把接口中的金额（分）转成整数分，兼容数字和字符串。
int? parseCampusCardFen(Object? value) {
  if (value is int) return value;
  if (value is num) return value.isFinite ? value.round() : null;
  if (value is String) {
    final text = value.trim().replaceAll(',', '');
    if (text.isEmpty) return null;
    final parsed = num.tryParse(text);
    if (parsed == null || !parsed.isFinite) return null;
    return parsed.round();
  }
  return null;
}

/// 解析 `lostflag` / `freezeflag` 一类的标记，兼容 1、'1' 与 true。
bool parseCampusCardFlag(Object? value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final text = value.trim().toLowerCase();
    if (text.isEmpty) return false;
    if (text == 'true' || text == 'yes' || text == 'y') return true;
    final parsed = num.tryParse(text);
    return parsed != null && parsed != 0;
  }
  return false;
}

/// 不带货币符号的元金额文本，固定两位小数，如 `12.30`。
String formatCampusCardYuan(int fen) {
  final abs = fen.abs();
  final cents = (abs % 100).toString().padLeft(2, '0');
  return '${abs ~/ 100}.$cents';
}

/// 带货币符号的元金额文本，如 `¥12.30`、`-¥1.00`。
String formatCampusCardMoney(int fen) =>
    '${fen < 0 ? '-' : ''}¥${formatCampusCardYuan(fen)}';

String _text(Object? value) => value == null ? '' : '$value'.trim();

int _count(Object? value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.isFinite ? value.round() : fallback;
  if (value is String) {
    final parsed = int.tryParse(value.trim());
    return parsed ?? fallback;
  }
  return fallback;
}

DateTime? _parseTime(String value) {
  final text = value.trim();
  if (text.isEmpty) return null;
  final normalized = text.replaceAll('/', '-');
  final direct = DateTime.tryParse(normalized);
  if (direct != null) return direct;
  final match = RegExp(
    r'^(\d{4})-(\d{1,2})-(\d{1,2})(?:[ T](\d{1,2}):(\d{1,2})(?::(\d{1,2}))?)?',
  ).firstMatch(normalized);
  if (match == null) return null;
  return DateTime(
    int.parse(match.group(1)!),
    int.parse(match.group(2)!),
    int.parse(match.group(3)!),
    int.tryParse(match.group(4) ?? '') ?? 0,
    int.tryParse(match.group(5) ?? '') ?? 0,
    int.tryParse(match.group(6) ?? '') ?? 0,
  );
}

/// 校园卡列表中的一张卡。
class CampusCard {
  const CampusCard({
    required this.account,
    required this.cardName,
    required this.lost,
    required this.frozen,
  });

  /// 卡片账号，仅用于查询当前卡，不写入日志或本地缓存。
  final String account;
  final String cardName;
  final bool lost;
  final bool frozen;

  String get displayName => cardName.isEmpty ? '校园卡' : cardName;

  bool get isNormal => !lost && !frozen;

  /// 界面用于区分多张卡的脱敏尾号。
  String get maskedAccount {
    final value = account.trim();
    if (value.isEmpty) return '';
    if (value.length <= 4) return '尾号 $value';
    return '尾号 ${value.substring(value.length - 4)}';
  }

  factory CampusCard.fromJson(Map<String, dynamic> json) => CampusCard(
    account: _text(json['account'] ?? json['accountNo'] ?? json['cardNo']),
    cardName: _text(json['cardname'] ?? json['card_name'] ?? json['cardName']),
    lost: parseCampusCardFlag(json['lostflag'] ?? json['lost_flag']),
    frozen: parseCampusCardFlag(json['freezeflag'] ?? json['freeze_flag']),
  );
}

/// 解析 `getCampusCards` 的 `data` 区；没有卡片时返回空列表。
List<CampusCard> parseCampusCards(Map<String, dynamic> data) {
  final raw = data['card'] ?? data['cards'];
  if (raw == null) return const [];
  if (raw is! List) {
    throw const FormatException('校园卡列表格式异常');
  }
  return List.unmodifiable(
    [
      for (final item in raw)
        if (item is Map) CampusCard.fromJson(Map<String, dynamic>.from(item)),
    ].where((card) => card.account.isNotEmpty),
  );
}

/// 某张校园卡里的电子账户（`accinfo[]`）。
class CampusSubAccount {
  const CampusSubAccount({
    required this.name,
    required this.type,
    required this.balanceFen,
  });

  final String name;
  final String type;
  final int balanceFen;

  String get displayName {
    if (name.isNotEmpty) return name;
    if (type.isNotEmpty) return '电子账户 $type';
    return '电子账户';
  }

  factory CampusSubAccount.fromJson(Map<String, dynamic> json) =>
      CampusSubAccount(
        name: _text(json['name']),
        type: _text(json['type']),
        balanceFen: parseCampusCardFen(json['balance']) ?? 0,
      );
}

/// 选中卡的详情与余额，来自 `queryCard`。
class CampusCardDetail {
  const CampusCardDetail({
    required this.account,
    required this.cardName,
    required this.lost,
    required this.frozen,
    required this.balanceFen,
    required this.subAccounts,
  });

  final String account;
  final String cardName;
  final bool lost;
  final bool frozen;

  /// 校园卡余额（分）：`db_balance + unsettle_amount`。
  final int balanceFen;
  final List<CampusSubAccount> subAccounts;

  String get displayName => cardName.isEmpty ? '校园卡' : cardName;

  bool get isNormal => !lost && !frozen;

  String get maskedAccount {
    final value = account.trim();
    if (value.isEmpty) return '';
    if (value.length <= 4) return '尾号 $value';
    return '尾号 ${value.substring(value.length - 4)}';
  }

  /// 从 `queryCard` 的 `data` 区解析详情。
  ///
  /// `data.card[0]` 保存余额与 `accinfo`；列表页已知的卡名与状态作为缺失时的兜底。
  factory CampusCardDetail.fromApi(
    Map<String, dynamic> data, {
    required String account,
    String? fallbackName,
    bool fallbackLost = false,
    bool fallbackFrozen = false,
  }) {
    final rawCards = data['card'];
    Map<String, dynamic>? card;
    if (rawCards is List) {
      for (final item in rawCards) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        card ??= map;
        if (_text(map['account']) == account) {
          card = map;
          break;
        }
      }
    } else if (rawCards is Map) {
      card = Map<String, dynamic>.from(rawCards);
    }
    if (card == null) {
      throw const FormatException('校园卡详情缺少卡片信息');
    }
    final db = parseCampusCardFen(card['db_balance']);
    if (db == null) {
      throw const FormatException('校园卡详情缺少余额');
    }
    final unsettled = parseCampusCardFen(card['unsettle_amount']) ?? 0;
    final rawAccounts = card['accinfo'] ?? data['accinfo'];
    final subAccounts = <CampusSubAccount>[];
    if (rawAccounts is List) {
      for (final item in rawAccounts) {
        if (item is Map) {
          subAccounts.add(
            CampusSubAccount.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    final cardName = _text(card['cardname'] ?? card['card_name']);
    final resolvedAccount = _text(card['account']);
    return CampusCardDetail(
      account: resolvedAccount.isEmpty ? account : resolvedAccount,
      cardName: cardName.isEmpty ? (fallbackName ?? '') : cardName,
      lost: card.containsKey('lostflag')
          ? parseCampusCardFlag(card['lostflag'])
          : fallbackLost,
      frozen: card.containsKey('freezeflag')
          ? parseCampusCardFlag(card['freezeflag'])
          : fallbackFrozen,
      balanceFen: db + unsettled,
      subAccounts: List.unmodifiable(subAccounts),
    );
  }
}

/// 一条个人消费流水。
class CampusTurnoverRecord {
  const CampusTurnoverRecord({
    required this.amountFen,
    required this.isIncome,
    required this.type,
    required this.summary,
    required this.orderId,
    required this.timeText,
    required this.happenedAt,
  });

  /// 金额绝对值（分），展示时按 [isIncome] 决定正负号。
  final int amountFen;

  /// `typeFrom == '1'` 为收入/充值，其余为支出。
  final bool isIncome;
  final String type;

  /// 流水摘要（`resume`）。
  final String summary;

  /// 订单号，仅用于分页去重，不写入日志或本地缓存。
  final String orderId;

  /// 接口给出的展示时间原文。
  final String timeText;

  /// 解析出的发生时间；无法解析时为 null。
  final DateTime? happenedAt;

  bool get isExpense => !isIncome;

  String get title => summary.isNotEmpty ? summary : (isIncome ? '充值' : '消费');

  String get dateLabel {
    final time = happenedAt;
    if (time != null) {
      final month = time.month.toString().padLeft(2, '0');
      final day = time.day.toString().padLeft(2, '0');
      return '${time.year}-$month-$day';
    }
    final text = timeText.trim();
    if (text.isEmpty) return '未知日期';
    final space = text.indexOf(' ');
    return space > 0 ? text.substring(0, space) : text;
  }

  String get clockLabel {
    final time = happenedAt;
    if (time != null) {
      final hour = time.hour.toString().padLeft(2, '0');
      final minute = time.minute.toString().padLeft(2, '0');
      return '$hour:$minute';
    }
    final text = timeText.trim();
    final space = text.indexOf(' ');
    if (space < 0 || space + 1 >= text.length) return '';
    final rest = text.substring(space + 1);
    return rest.length >= 5 ? rest.substring(0, 5) : rest;
  }

  String get signedAmountText =>
      '${isIncome ? '+' : '-'}¥${formatCampusCardYuan(amountFen)}';

  /// 分页合并时的去重键（仅内存使用）。
  String get dedupeKey => orderId.isNotEmpty
      ? 'id:$orderId'
      : 'row:$timeText|$amountFen|${isIncome ? 'in' : 'out'}|$summary';

  factory CampusTurnoverRecord.fromJson(Map<String, dynamic> json) {
    final amount = parseCampusCardFen(json['tranamt'])?.abs() ?? 0;
    final typeFrom = _text(json['typeFrom'] ?? json['typefrom']);
    final effect = _text(json['effectdateStr'] ?? json['effectdate']);
    final normal = _text(
      json['jndatetimeStr'] ?? json['jnditetimeStr'] ?? json['jndatetime'],
    );
    final timeText = effect.isNotEmpty ? effect : normal;
    return CampusTurnoverRecord(
      amountFen: amount,
      isIncome: typeFrom == '1',
      type: _text(json['type']),
      summary: _text(json['resume'] ?? json['summary']),
      orderId: _text(json['orderId'] ?? json['orderid']),
      timeText: timeText,
      happenedAt: _parseTime(timeText),
    );
  }
}

/// 个人流水分页（`personal/turnover` 的 `data`）。
class CampusTurnoverPage {
  const CampusTurnoverPage({
    required this.records,
    required this.current,
    required this.pages,
    required this.total,
  });

  final List<CampusTurnoverRecord> records;
  final int current;
  final int pages;
  final int total;

  bool get hasMore => pages > 0 && current < pages;

  factory CampusTurnoverPage.fromApi(
    Map<String, dynamic> data, {
    required int requestedCurrent,
    required int requestedSize,
  }) {
    final rawRecords = data['records'];
    if (rawRecords != null && rawRecords is! List) {
      throw const FormatException('流水记录格式异常');
    }
    final records = List<CampusTurnoverRecord>.unmodifiable([
      for (final item in (rawRecords as List?) ?? const [])
        if (item is Map)
          CampusTurnoverRecord.fromJson(Map<String, dynamic>.from(item)),
    ]);
    final responseCurrent = _count(data['current']);
    final pages = _count(data['pages']);
    final total = _count(data['total'], fallback: records.length);
    final current = responseCurrent > 0 ? responseCurrent : requestedCurrent;
    return CampusTurnoverPage(
      records: records,
      current: current,
      pages: pages,
      total: total,
    );
  }
}

/// 本月消费/充值统计（仅根据当前已加载流水在本地汇总）。
class CampusMonthStats {
  const CampusMonthStats({
    required this.spentFen,
    required this.incomeFen,
    required this.expenseCount,
    required this.incomeCount,
  });

  final int spentFen;
  final int incomeFen;
  final int expenseCount;
  final int incomeCount;

  int get count => expenseCount + incomeCount;

  int get netFen => incomeFen - spentFen;

  factory CampusMonthStats.fromRecords(
    Iterable<CampusTurnoverRecord> records, {
    required DateTime now,
  }) {
    var spent = 0;
    var income = 0;
    var expenses = 0;
    var incomes = 0;
    for (final record in records) {
      final time = record.happenedAt;
      if (time == null || time.year != now.year || time.month != now.month) {
        continue;
      }
      if (record.isIncome) {
        income += record.amountFen;
        incomes++;
      } else {
        spent += record.amountFen;
        expenses++;
      }
    }
    return CampusMonthStats(
      spentFen: spent,
      incomeFen: income,
      expenseCount: expenses,
      incomeCount: incomes,
    );
  }
}
