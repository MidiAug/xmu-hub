final _cardBalanceRe = RegExp(
  r'余额[^0-9¥￥]{0,8}[¥￥]?\s*([0-9]{1,6}(?:\.[0-9]{1,2})?)',
);
final _cardAmountRe = RegExp(r'[¥￥]\s*([0-9]{1,6}(?:\.[0-9]{1,2})?)');
final _electricityRe = RegExp(
  r'((?:剩余电量|电量余额|电费余额|剩余金额)[^0-9]{0,8}([0-9]{1,6}(?:\.[0-9]{1,2})?)\s*(度|kWh|kwh|元)?)',
);
final _electricityLooseRe = RegExp(
  r'([0-9]{1,6}(?:\.[0-9]{1,2})?)\s*(度|kWh|kwh)',
);

/// 超过这个时长就提示「可能已过期」，不把旧值当当前值。
const lifeServiceFreshness = Duration(hours: 6);

/// 校园卡可用余额（元）。只有页面出现「余额」时才接受裸 `¥xx` 兜底，
/// 避免把「充值 ¥50」这类金额当成余额。
double? parseCampusCardBalance(String text) {
  final byLabel = _cardBalanceRe.firstMatch(text);
  final fallback = text.contains('余额') ? _cardAmountRe.firstMatch(text) : null;
  final raw = byLabel?.group(1) ?? fallback?.group(1);
  if (raw == null) return null;
  return double.tryParse(raw);
}

/// 电费的原始读数，例如 `45.6 度`、`12.30 元`；单位由页面决定，这里不换算。
String? parseElectricityReading(String text) {
  final labelled = _electricityRe.firstMatch(text);
  if (labelled != null) {
    final value = labelled.group(2);
    final unit = labelled.group(3);
    return unit == null ? '$value 度' : '$value $unit';
  }
  final loose = _electricityLooseRe.firstMatch(text);
  if (loose != null) return '${loose.group(1)} ${loose.group(2)}';
  return null;
}

/// 最近一次尝试的结果。卡片用它决定提示文案，不用它覆盖已有数值。
enum LifeUpdateIssue { none, needsLogin, unreachable, failed }

class LifeServiceSnapshot {
  const LifeServiceSnapshot({
    this.cardBalance,
    this.cardUpdatedAt,
    this.electricity,
    this.powerUpdatedAt,
    this.issue = LifeUpdateIssue.none,
    this.attemptedAt,
    this.cardAccount,
    bool cardLost = false,
    bool cardFrozen = false,
    this.cardExpiry,
  })
    // ignore: prefer_initializing_formals
    : _cardLost = cardLost,
       // ignore: prefer_initializing_formals
       _cardFrozen = cardFrozen;

  final double? cardBalance;
  final DateTime? cardUpdatedAt;
  final String? electricity;
  final DateTime? powerUpdatedAt;
  final LifeUpdateIssue issue;
  final DateTime? attemptedAt;

  /// 校园卡卡号（来自 ecardpay 的 GetCardInfo）。
  final String? cardAccount;

  // 存成可空、对外暴露非空 getter：热重载时旧实例没有这些字段会读到 null，
  // 直接声明 `bool` 会抛 "type 'Null' is not a subtype of type 'bool'"。
  final bool? _cardLost;
  final bool? _cardFrozen;

  /// 挂失 / 冻结状态，直接来自接口的 `lostflag` / `freezeflag`。
  bool get cardLost => _cardLost ?? false;
  bool get cardFrozen => _cardFrozen ?? false;

  /// 有效期，接口给的是 `yyyyMMdd`。
  final String? cardExpiry;

  bool get hasAny => cardBalance != null || electricity != null;

  LifeServiceSnapshot merge(String pageText, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final card = parseCampusCardBalance(pageText);
    final power = parseElectricityReading(pageText);
    if (card == null && power == null) return this;
    return LifeServiceSnapshot(
      cardBalance: card ?? cardBalance,
      cardUpdatedAt: card == null ? cardUpdatedAt : at,
      electricity: power ?? electricity,
      powerUpdatedAt: power == null ? powerUpdatedAt : at,
      issue: LifeUpdateIssue.none,
      attemptedAt: at,
      cardAccount: cardAccount,
      cardLost: cardLost,
      cardFrozen: cardFrozen,
      cardExpiry: cardExpiry,
    );
  }

  /// 用 `/User/GetCardInfo` 的实抓数据覆盖余额与电费账户。
  LifeServiceSnapshot applyCardInfo(
    double balanceYuan,
    double electricityYuan, {
    String? account,
    bool lost = false,
    bool frozen = false,
    String? expiry,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    return LifeServiceSnapshot(
      cardBalance: balanceYuan,
      cardUpdatedAt: at,
      electricity: '${electricityYuan.toStringAsFixed(2)} 元',
      powerUpdatedAt: at,
      issue: LifeUpdateIssue.none,
      attemptedAt: at,
      cardAccount: account ?? cardAccount,
      cardLost: lost,
      cardFrozen: frozen,
      cardExpiry: expiry ?? cardExpiry,
    );
  }

  /// 记一次失败的尝试：数值与读取时间不动，只改提示。
  LifeServiceSnapshot markAttempt(LifeUpdateIssue value, {DateTime? now}) =>
      LifeServiceSnapshot(
        cardBalance: cardBalance,
        cardUpdatedAt: cardUpdatedAt,
        electricity: electricity,
        powerUpdatedAt: powerUpdatedAt,
        issue: value,
        attemptedAt: now ?? DateTime.now(),
        cardAccount: cardAccount,
        cardLost: cardLost,
        cardFrozen: cardFrozen,
        cardExpiry: cardExpiry,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'cardBalance': cardBalance,
    'cardUpdatedAt': cardUpdatedAt?.toIso8601String(),
    'electricity': electricity,
    'powerUpdatedAt': powerUpdatedAt?.toIso8601String(),
    'issue': issue.name,
    'attemptedAt': attemptedAt?.toIso8601String(),
    'cardAccount': cardAccount,
    'cardLost': cardLost,
    'cardFrozen': cardFrozen,
    'cardExpiry': cardExpiry,
  };

  static LifeServiceSnapshot fromJson(Map<String, dynamic> json) {
    double? money(Object? value) =>
        value is num ? value.toDouble() : double.tryParse('${value ?? ''}');
    DateTime? time(Object? value) =>
        value is String ? DateTime.tryParse(value) : null;
    final issue = LifeUpdateIssue.values.firstWhere(
      (value) => value.name == json['issue'],
      orElse: () => LifeUpdateIssue.none,
    );
    return LifeServiceSnapshot(
      cardBalance: money(json['cardBalance']),
      cardUpdatedAt: time(json['cardUpdatedAt']),
      electricity: json['electricity'] as String?,
      powerUpdatedAt: time(json['powerUpdatedAt']),
      issue: issue,
      attemptedAt: time(json['attemptedAt']),
      cardAccount: json['cardAccount'] as String?,
      cardLost: json['cardLost'] == true,
      cardFrozen: json['cardFrozen'] == true,
      cardExpiry: json['cardExpiry'] as String?,
    );
  }
}
