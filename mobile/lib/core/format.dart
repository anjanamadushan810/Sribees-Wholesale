import 'package:intl/intl.dart';

/// Money is kept as whole cents, so it is never rounded.
int parseMoney(String text) {
  final negative = text.startsWith('-');
  final parts = (negative ? text.substring(1) : text).split('.');
  final cents = parts.length > 1 ? parts[1].padRight(2, '0') : '00';
  final value = int.parse(parts[0]) * 100 + int.parse(cents);
  return negative ? -value : value;
}

/// What a person typed, for example "1,250.5". Null when it is not an amount.
int? parseTypedMoney(String text) {
  final clean = text.replaceAll(RegExp(r'[,\s]'), '');
  if (!RegExp(r'^\d{1,10}(\.\d{1,2})?$').hasMatch(clean)) return null;
  final cents = parseMoney(clean);
  return cents > 0 ? cents : null;
}

String moneyForApi(int cents) =>
    '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

String formatMoney(int cents) {
  final amount = cents.abs();
  final whole = NumberFormat('#,##0', 'en').format(amount ~/ 100);
  final rest = (amount % 100).toString().padLeft(2, '0');
  return '${cents < 0 ? '-' : ''}Rs. $whole.$rest';
}

/// Sri Lankan time, whatever the phone is set to.
String formatDate(DateTime time) {
  final local = time.toUtc().add(const Duration(hours: 5, minutes: 30));
  String two(int number) => number.toString().padLeft(2, '0');
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '$hour:${two(local.minute)} ${local.hour < 12 ? 'AM' : 'PM'}';
}
