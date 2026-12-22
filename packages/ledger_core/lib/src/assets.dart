/// Local asset-management domain: what the user owns and owes.
///
/// This data is personal and stays on this device only; it is not linked to
/// ledgers, entries or cloud sync.
library;

/// Whether an account adds to or subtracts from net worth.
enum AssetKind { asset, liability }

extension AssetKindX on AssetKind {
  static AssetKind fromName(String value) =>
      value == 'liability' ? AssetKind.liability : AssetKind.asset;

  String get wire => name;
}

/// A user-defined asset or liability account.
class AssetAccount {
  const AssetAccount({
    required this.id,
    required this.name,
    required this.kind,
    required this.category,
    required this.balanceCents,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final AssetKind kind;

  /// Preset category key from `asset_categories.dart`, e.g. `cash`, `house`.
  final String category;

  /// Current value in integer cents, as entered by the user. For a liability
  /// this is the amount owed (always >= 0). Cash etc. may be 0.
  final int balanceCents;
  final int createdAt;
  final int updatedAt;

  bool get isLiability => kind == AssetKind.liability;

  /// Signed contribution to net worth: assets positive, liabilities negative.
  int get netWorthContributionCents =>
      isLiability ? -balanceCents : balanceCents;

  AssetAccount copyWith({
    String? name,
    AssetKind? kind,
    String? category,
    int? balanceCents,
    int? updatedAt,
  }) =>
      AssetAccount(
        id: id,
        name: name ?? this.name,
        kind: kind ?? this.kind,
        category: category ?? this.category,
        balanceCents: balanceCents ?? this.balanceCents,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'kind': kind.wire,
        'category': category,
        'balance_cents': balanceCents,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory AssetAccount.fromMap(Map<String, Object?> m) => AssetAccount(
        id: m['id'] as String,
        name: m['name'] as String,
        kind: AssetKindX.fromName((m['kind'] as String?) ?? 'asset'),
        category: (m['category'] as String?) ?? 'other',
        balanceCents: (m['balance_cents'] as num?)?.toInt() ?? 0,
        createdAt: (m['created_at'] as num?)?.toInt() ?? 0,
        updatedAt: (m['updated_at'] as num?)?.toInt() ?? 0,
      );
}

/// Totals shown at the top of the asset page. Sums are in integer cents.
class AssetSummary {
  const AssetSummary({
    required this.totalAssetsCents,
    required this.totalLiabilitiesCents,
    required this.assetCount,
    required this.liabilityCount,
  });

  final int totalAssetsCents;
  final int totalLiabilitiesCents;
  final int assetCount;
  final int liabilityCount;

  int get netWorthCents => totalAssetsCents - totalLiabilitiesCents;

  static const zero = AssetSummary(
    totalAssetsCents: 0,
    totalLiabilitiesCents: 0,
    assetCount: 0,
    liabilityCount: 0,
  );
}

AssetSummary summarizeAssets(Iterable<AssetAccount> accounts) {
  var assets = 0;
  var liabilities = 0;
  var assetCount = 0;
  var liabilityCount = 0;
  for (final a in accounts) {
    if (a.isLiability) {
      liabilities += a.balanceCents;
      liabilityCount++;
    } else {
      assets += a.balanceCents;
      assetCount++;
    }
  }
  return AssetSummary(
    totalAssetsCents: assets,
    totalLiabilitiesCents: liabilities,
    assetCount: assetCount,
    liabilityCount: liabilityCount,
  );
}

/// Preset categories offered in the account editor. `kind` decides which
/// section of the picker they appear in.
class AssetCategory {
  const AssetCategory(this.key, this.label, this.kind, this.icon);

  final String key;
  final String label;
  final AssetKind kind;

  /// Icon/tint family mapped in the UI layer.
  final String icon;
}

const List<AssetCategory> kAssetCategories = [
  AssetCategory('cash', '现金', AssetKind.asset, 'cash'),
  AssetCategory('deposit', '银行存款', AssetKind.asset, 'bank'),
  AssetCategory('fund', '基金', AssetKind.asset, 'fund'),
  AssetCategory('stock', '股票', AssetKind.asset, 'stock'),
  AssetCategory('gold', '黄金', AssetKind.asset, 'gold'),
  AssetCategory('house', '房产', AssetKind.asset, 'house'),
  AssetCategory('car', '车辆', AssetKind.asset, 'car'),
  AssetCategory('jewelry', '首饰', AssetKind.asset, 'jewelry'),
  AssetCategory('receivable', '应收款', AssetKind.asset, 'receivable'),
  AssetCategory('other_asset', '其他资产', AssetKind.asset, 'other'),
  AssetCategory('credit_card', '信用卡', AssetKind.liability, 'credit'),
  AssetCategory('loan', '贷款', AssetKind.liability, 'loan'),
  AssetCategory('payable', '应付款', AssetKind.liability, 'receivable'),
  AssetCategory('other_liability', '其他负债', AssetKind.liability, 'other'),
];

List<AssetCategory> assetCategoriesFor(AssetKind kind) =>
    kAssetCategories.where((c) => c.kind == kind).toList();

AssetCategory assetCategoryByKey(String key) {
  for (final c in kAssetCategories) {
    if (c.key == key) return c;
  }
  return kAssetCategories.last;
}

String assetCategoryLabel(String key) => assetCategoryByKey(key).label;

/// Largest single account balance: 9,999,999,999.99 元.
/// Houses and other big assets can exceed the per-entry limit of 9,999,999.99.
const int kMaxAssetBalanceCents = 999999999999;

/// Parses an asset value typed by the user. Unlike [parseCents] zero is a
/// valid amount (an empty wallet / a paid-off card), and larger amounts such
/// as a house price are accepted up to [kMaxAssetBalanceCents].
/// Returns null for invalid input.
int? parseAssetCents(String raw) {
  final input = raw.trim().replaceAll(',', '').replaceAll('，', '').replaceAll(' ', '');
  if (input.isEmpty) return null;
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(input)) return null;
  final parts = input.split('.');
  final whole = int.tryParse(parts[0]);
  if (whole == null) return null;
  final frac = parts.length == 2 ? int.parse(parts[1].padRight(2, '0')) : 0;
  // Avoid overflow by checking the maximum whole part before multiplying.
  if (whole > kMaxAssetBalanceCents ~/ 100) return null;
  final cents = whole * 100 + frac;
  if (cents > kMaxAssetBalanceCents) return null;
  return cents;
}

/// User-facing error for an invalid asset amount, or null when valid.
String? validateAssetAmountText(String text) {
  if (text.trim().isEmpty) return '请输入金额';
  if (RegExp(r'^-').hasMatch(text.trim())) return '金额不能为负数';
  if (parseAssetCents(text) == null) {
    return '请输入 0–9,999,999,999.99 之间的金额（最多两位小数）';
  }
  return null;
}
