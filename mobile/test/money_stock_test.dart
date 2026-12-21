import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sribees_wholesale/core/format.dart';
import 'package:sribees_wholesale/core/models.dart';

import 'fake_server.dart';

/// What the app sends when money or stock changes.
void main() {
  late FakeServer server;
  final shop = {
    ...user(),
    'phone': '',
    'address': '',
    'is_active': true,
    'balance': '260.00',
  };
  Json bill(String due) => {
    'id': 'bill-1',
    'bill_no': 1001,
    'kind': 'order',
    'shop_name': 'Nimal Stores',
    'status': due == '0.00' ? 'paid' : 'unpaid',
    'issued_at': '2026-12-20T04:00:00Z',
    'total': '260.00',
    'paid': '0.00',
    'due': due,
  };
  final payment = {
    'type': 'payment',
    'id': 'payment-1',
    'kind': 'account',
    'at': '2026-12-20T04:00:00Z',
    'amount': '100.00',
    'bill_no': null,
    'note': '',
    'voided_at': null,
    'void_reason': null,
  };

  setUp(() {
    server = FakeServer()
      ..on('GET /orders', page([order()]))
      ..on('GET /orders/order-1', order())
      ..on('GET /products', page([product(stock: 10)]))
      ..on('GET /shops', page([shop]))
      ..on('GET /shops/shop-id', shop)
      ..on('GET /shops/shop-id/account', page([payment], {'balance': '260.00'}))
      ..on('GET /bills', page([bill('260.00')]))
      ..on('GET /bills/bill-1', bill('260.00'));
  });

  Future<void> openShop(WidgetTester tester) async {
    await startApp(tester, server, loggedIn: user(admin: true));
    await tap(tester, find.text('Shops'));
    await tap(tester, find.text('Nimal Stores'));
  }

  test('money survives the way to the server and back', () {
    for (var cents = 1; cents < 2000000; cents += 37) {
      expect(parseMoney(moneyForApi(cents)), cents);
      expect(parseTypedMoney(formatMoney(cents).substring(4)), cents);
    }
  });

  test('totals are exact where floating point is not', () {
    final item = OrderItem.fromJson({
      'id': 'i',
      'name': 'x',
      'size_text': '',
      'unit_price': '0.10',
      'qty_ordered': 3,
      'qty_delivered': null,
    });
    expect(0.1 * 3 == 0.3, isFalse);
    expect(item.total, 30);
  });

  testWidgets('settling sends what is left, and a retry is the same payment', (
    tester,
  ) async {
    await openShop(tester);
    await tap(tester, find.widgetWithText(Tab, 'Bills'));
    await tap(tester, find.text('B-1001'));
    await tap(tester, find.widgetWithText(FilledButton, 'Settle this bill'));
    for (var attempt = 0; attempt < 2; attempt++) {
      await tap(tester, find.widgetWithText(FilledButton, 'Save'));
      await tap(tester, find.text('Yes'));
      expect(find.textContaining('Cannot connect'), findsOneWidget);
    }

    final sent = server.sent('POST /bills/bill-1/settle');
    expect([for (final body in sent) body['amount']], ['260.00', '260.00']);
    expect(sent.first['client_request_id'], sent.last['client_request_id']);
  });

  testWidgets('a corrected amount is a new payment', (tester) async {
    await openShop(tester);
    await tap(tester, find.text('Receive money'));
    for (final amount in ['100', '150']) {
      await tester.enterText(find.byType(TextFormField), amount);
      await tap(tester, find.widgetWithText(FilledButton, 'Save'));
      await tap(tester, find.text('Yes'));
    }

    final sent = server.sent('POST /shops/shop-id/payments');
    expect([for (final body in sent) body['amount']], ['100.00', '150.00']);
    expect(
      sent.first['client_request_id'],
      isNot(sent.last['client_request_id']),
    );
  });

  testWidgets('money is not sent when the amount is wrong or not confirmed', (
    tester,
  ) async {
    await openShop(tester);
    await tap(tester, find.text('Receive money'));
    for (final bad in ['', '0', '-5', '1.234', 'abc']) {
      await tester.enterText(find.byType(TextFormField), bad);
      await tap(tester, find.widgetWithText(FilledButton, 'Save'));
      expect(find.text('Yes'), findsNothing, reason: bad);
    }
    await tester.enterText(find.byType(TextFormField), '50');
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));
    await tap(tester, find.text('Cancel'));

    expect(server.sent('POST /shops/shop-id/payments'), isEmpty);
  });

  testWidgets('cancelling a payment needs a reason', (tester) async {
    server.on('POST /payments/payment-1/void', {});
    await openShop(tester);
    await tap(tester, find.text('− Rs. 100.00'));
    final button = find.widgetWithText(FilledButton, 'Cancel payment');
    await tap(tester, button);
    expect(server.sent('POST /payments/payment-1/void'), isEmpty);

    await tester.enterText(find.byType(TextFormField), 'wrong shop');
    await tap(tester, button);

    expect(server.sent('POST /payments/payment-1/void').single, {
      'reason': 'wrong shop',
    });
  });

  testWidgets('stock goes up and down by what was typed', (tester) async {
    server.on('POST /products/soap/stock', product(stock: 15));
    await startApp(tester, server, loggedIn: user(admin: true));
    await tap(tester, find.text('Products'));
    await tap(tester, find.text('Soap'));
    for (final (button, amount) in [('Add', '5'), ('Take away', '3')]) {
      await tap(tester, find.text('Change stock'));
      await tester.enterText(find.byType(TextField).last, '0');
      await tap(tester, find.text(button));
      expect(find.text('Enter a whole number'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, amount);
      await tap(tester, find.text(button));
    }

    expect(
      [
        for (final body in server.sent('POST /products/soap/stock'))
          body['change'],
      ],
      [5, -3],
    );
  });

  testWidgets('a changed price is shown before the order is sent again', (
    tester,
  ) async {
    await startApp(tester, server, loggedIn: user());
    await tap(tester, find.widgetWithText(FilledButton, 'Add'));
    server.on('POST /orders', {
      'detail': {
        'code': 'cart_problems',
        'items': [
          {
            'product_id': 'soap',
            'reason': 'price_changed',
            'shop_price': '95.00',
          },
        ],
      },
    }, status: 409);
    await tap(tester, find.text('Cart'));
    await tap(tester, find.text('Place order'));
    await tap(tester, find.text('Yes'));
    expect(find.textContaining('Rs. 95.00'), findsWidgets);
    // Known problem: the message covers the button until it goes away.
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
    server.on('POST /orders', order(), status: 201);
    await tap(tester, find.text('Place order'));
    await tap(tester, find.text('Yes'));

    final prices = [
      for (final body in server.sent('POST /orders'))
        ((body['items'] as List).single as Json)['shop_price'],
    ];
    expect(prices, ['80.00', '95.00']);
  });

  testWidgets('a full delivery is not sent before the money is answered', (
    tester,
  ) async {
    server.on('POST /orders/order-1/deliver', order(status: 'delivered'));
    await startApp(tester, server, loggedIn: user(admin: true));
    await tap(tester, find.text('Nimal Stores'));
    await tap(tester, find.text('Mark delivered'));
    final button = find.widgetWithText(FilledButton, 'Mark delivered');
    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    await tap(tester, find.text('All paid'));
    await tap(tester, button);
    await tap(tester, find.text('Yes'));

    final sent = server.sent('POST /orders/order-1/deliver').single;
    expect((sent['payment'], sent.containsKey('amount')), ('full', false));
  });
}
