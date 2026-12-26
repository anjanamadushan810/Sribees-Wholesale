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

  testWidgets('goods of Sribees Online can only be hidden', (tester) async {
    final soap = {
      ...product(),
      'size_value': null,
      'size_unit': null,
      'size_text': '',
      'is_online': true,
    };
    server
      ..on('GET /products', page([soap]))
      ..on('PATCH /products/soap', {...soap, 'is_active': false});
    await startApp(tester, server, loggedIn: user(admin: true));
    await tap(tester, find.text('Products'));
    await tap(tester, find.text('Soap'));

    expect(find.byType(TextFormField), findsNothing);
    expect(find.text('Change stock'), findsNothing);
    await tap(tester, find.byType(SwitchListTile));
    await tap(tester, find.text('Save'));

    expect(server.sent('PATCH /products/soap').single, {'is_active': false});
  });

  testWidgets('a retried stock change counts once, the next one counts again', (
    tester,
  ) async {
    await startApp(tester, server, loggedIn: user(admin: true));
    await tap(tester, find.text('Products'));
    await tap(tester, find.text('Soap'));
    for (var attempt = 0; attempt < 4; attempt++) {
      // The signal comes back for the third attempt.
      if (attempt == 2) {
        server.on('POST /products/soap/stock', product(stock: 15));
      }
      await tap(tester, find.text('Change stock'));
      await tester.enterText(find.byType(TextField).last, '5');
      await tap(tester, find.text('Add'));
      expect(
        find.textContaining('Cannot connect'),
        attempt < 2 ? findsOneWidget : findsNothing,
      );
    }

    final ids = [
      for (final body in server.sent('POST /products/soap/stock'))
        body['client_request_id'],
    ];
    expect(ids, [ids[0], ids[0], ids[0], isNot(ids[0])]);
  });

  testWidgets('a retried new product is the same product', (tester) async {
    await startApp(tester, server, loggedIn: user(admin: true));
    await tap(tester, find.text('Products'));
    await tap(tester, find.byType(FloatingActionButton));
    for (final (index, value) in ['Tea', '200', '10', '80', '100'].indexed) {
      await tester.enterText(find.byType(TextFormField).at(index), value);
    }
    for (var attempt = 0; attempt < 2; attempt++) {
      await tap(tester, find.widgetWithText(FilledButton, 'Save'));
      expect(find.textContaining('Cannot connect'), findsOneWidget);
    }

    final [first, second] = server.sent('POST /products');
    expect(first['stock_qty'], 10);
    expect(first['client_request_id'], isNotEmpty);
    expect(second, first);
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
    // The message must not cover the button.
    expect(find.textContaining('Some items have changed'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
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
    expect(find.text('Money taken'), findsOneWidget);
    await tap(tester, find.text('Yes'));

    final sent = server.sent('POST /orders/order-1/deliver').single;
    expect((sent['payment'], sent.containsKey('amount')), ('full', false));
  });

  testWidgets('warns when more money is typed than the bill', (tester) async {
    server.on('POST /orders/order-1/deliver', order(status: 'delivered'));
    await startApp(tester, server, loggedIn: user(admin: true));
    await tap(tester, find.text('Nimal Stores'));
    await tap(tester, find.text('Mark delivered'));
    await tap(tester, find.text('Part paid'));
    await tester.enterText(find.byType(TextFormField), '2400');
    await settle(tester);
    final warning = find.textContaining('Rs. 2,160.00 more than the bill');
    expect(warning, findsOneWidget);

    final button = find.widgetWithText(FilledButton, 'Mark delivered');
    await tap(tester, button);
    expect(warning, findsNWidgets(2));
    expect(find.text('Rs. 2,400.00'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(server.sent('POST /orders/order-1/deliver'), isEmpty);

    // It can also be right: the rest pays an old debt.
    await tap(tester, button);
    await tap(tester, find.text('Yes'));
    final sent = server.sent('POST /orders/order-1/deliver').single;
    expect(sent['amount'], '2400.00');
  });
}
