import 'package:flutter_test/flutter_test.dart';
import 'package:sribees_wholesale/core/format.dart';

void main() {
  test('reads money from the API without rounding', () {
    expect(parseMoney('1234.50'), 123450);
    expect(parseMoney('-0.05'), -5);
    expect(parseMoney('7'), 700);
    expect(parseMoney('9999999999.99'), 999999999999);
  });

  test('accepts only real amounts from people', () {
    expect(parseTypedMoney('1,250.5'), 125050);
    expect(parseTypedMoney(' 100 '), 10000);
    for (final bad in ['', '0', '-5', '1.234', 'abc', '1.2.3']) {
      expect(parseTypedMoney(bad), isNull, reason: bad);
    }
  });

  test('shows and sends money', () {
    expect(formatMoney(12000000), 'Rs. 120,000.00');
    expect(formatMoney(-5), '-Rs. 0.05');
    expect(moneyForApi(125005), '1250.05');
  });

  test('shows Sri Lankan time', () {
    expect(formatDate(DateTime.utc(2026, 1, 5, 6, 30)), '2026-01-05 12:00 PM');
    expect(formatDate(DateTime.utc(2026, 12, 21, 20)), '2026-12-22 1:30 AM');
  });
}
