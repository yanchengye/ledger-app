/// Money rules for the ledger app.
///
/// Every amount is stored as an integer number of **cents** (分). Never use
/// doubles for money: parse text into cents and format cents into text.
library;

/// Largest single-transaction amount accepted by the app: 9,999,999.99 元.
const int kMaxAmountCents = 999999999;

/// Largest amount accepted by the amount input: 9,999,999.99.
const String kMaxAmountText = '9999999.99';

/// Parses user input into integer cents.
///
/// Accepts plain decimal strings with at most two fractional digits, e.g.
/// `"12"`, `"12.3"`, `"0.05"`, `"1,234.50"`. Rejects negatives, empty strings,
/// more than two decimals, and values above [kMaxAmountCents].
///
/// Returns `null` when the input is not a valid amount.
int? parseCents(String raw) {
  final input = raw.trim().replaceAll(',', '').replaceAll('，', '');
  if (input.isEmpty) return null;
  if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(input)) return null;

  final parts = input.split('.');
  final whole = parts[0];
  final frac = parts.length == 2 ? parts[1] : '';
  if (frac.length > 2) return null;

  final wholeValue = int.tryParse(whole);
  if (wholeValue == null) return null;
  final fracValue = frac.isEmpty ? 0 : int.parse(frac.padRight(2, '0'));
  final cents = wholeValue * 100 + fracValue;
  if (cents <= 0) return null;
  if (cents > kMaxAmountCents) return null;
  return cents;
}

/// Formats cents as a plain amount string without the currency symbol,
/// e.g. `525380` -> `"5,253.80"`.
String formatCents(int cents, {bool grouping = true}) {
  final negative = cents < 0;
  final abs = cents.abs();
  final whole = (abs ~/ 100).toString();
  final frac = (abs % 100).toString().padLeft(2, '0');

  String wholeOut;
  if (grouping) {
    final buf = StringBuffer();
    for (var i = 0; i < whole.length; i++) {
      if (i > 0 && (whole.length - i) % 3 == 0) buf.write(',');
      buf.write(whole[i]);
    }
    wholeOut = buf.toString();
  } else {
    wholeOut = whole;
  }
  return '${negative ? '-' : ''}$wholeOut.$frac';
}

/// Formats a signed change amount with an explicit plus sign for positives.
String formatSignedCents(int cents, {bool grouping = true}) {
  final body = formatCents(cents.abs(), grouping: grouping);
  if (cents > 0) return '+$body';
  if (cents < 0) return '-$body';
  return body;
}

/// A tolerant amount input helper that keeps a user-typed buffer valid while
/// they type on a custom keypad.
///
/// Rules: digits are capped so the whole part never exceeds 7 digits; at most
/// one decimal point; at most two decimals; leading zeros collapse.
String appendAmountKey(String current, String key) {
  if (!RegExp(r'^\d$|^\.$').hasMatch(key)) return current;
  if (key == '.' && current.contains('.')) return current;

  var next = current;
  if (next.isEmpty && key == '.') next = '0';
  if (next.contains('.')) {
    final frac = next.split('.')[1];
    if (frac.length >= 2) return current;
  } else {
    if (next == '0' && key != '.') return key; // no "05"
    final wholeLength = next.length;
    if (wholeLength >= 7 && key != '.') return current;
  }
  return next + key;
}

/// Removes the last character from an amount input buffer.
String backspaceAmount(String current) {
  if (current.isEmpty) return current;
  return current.substring(0, current.length - 1);
}

/// Exact cents check: returns a user-facing error message, or null when valid.
String? validateAmountText(String text) {
  final cents = parseCents(text);
  if (cents == null) {
    if (text.trim().isEmpty) return '请输入金额';
    if (RegExp(r'^-').hasMatch(text.trim())) return '金额不能为负数';
    return '请输入 0.01–9,999,999.99 之间的金额';
  }
  return null;
}