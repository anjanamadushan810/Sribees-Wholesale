import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_server.dart';

void main() {
  late FakeServer server;

  setUp(() {
    server = FakeServer()
      ..on('GET /products', page([product()]))
      ..on('GET /orders', page([order()]))
      ..on('GET /orders/order-1', order())
      ..on('GET /bills', page([]))
      ..on('GET /shops', page([]))
      ..on('GET /me/account', page([], {'balance': '20000.00'}));
  });

  Future<void> logIn(WidgetTester tester, String button) async {
    await tester.enterText(find.byType(TextFormField).first, 'nimal');
    await tester.enterText(find.byType(TextFormField).last, 'secret');
    await tap(tester, find.widgetWithText(FilledButton, button));
  }

  testWidgets('starts in Sinhala and can switch to English', (tester) async {
    await startApp(tester, server, language: null);
    expect(find.text('ඇතුල් වෙන්න'), findsOneWidget);

    await tap(tester, find.text('English'));

    expect(find.text('Log in'), findsOneWidget);
  });

  testWidgets('a shop logs in and stays logged in', (tester) async {
    final store = await startApp(tester, server);
    server.on('POST /auth/login', {'token': 't', 'user': user()});

    await logIn(tester, 'Log in');

    expect(find.text('Soap'), findsOneWidget);
    expect(find.text('Sells at Rs. 100.00'), findsOneWidget);
    expect(store.value, contains('"token":"t"'));
  });

  testWidgets('explains a wrong password and a lost connection', (
    tester,
  ) async {
    await startApp(tester, server);
    await logIn(tester, 'Log in');
    expect(find.textContaining('Cannot connect'), findsOneWidget);

    server.on('POST /auth/login', {
      'detail': {'code': 'wrong_login'},
    }, status: 401);
    await logIn(tester, 'Log in');

    expect(find.text('Wrong username or password'), findsOneWidget);
  });

  testWidgets('goes back to login when the session has ended', (tester) async {
    server.on('GET /products', {
      'detail': {'code': 'login_required'},
    }, status: 401);

    final store = await startApp(tester, server, loggedIn: user());

    expect(find.text('Log in'), findsOneWidget);
    expect(store.value, isNull);
  });

  testWidgets('a shop cannot take more than the stock, then orders', (
    tester,
  ) async {
    await startApp(tester, server, loggedIn: user());
    await tap(tester, find.widgetWithText(FilledButton, 'Add'));
    await tap(tester, find.byIcon(Icons.add));
    await tap(tester, find.byIcon(Icons.add));
    final plus = tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.add),
        matching: find.byType(IconButton),
      ),
    );
    expect(plus.onPressed, isNull);

    server.on('POST /orders', order(), status: 201);
    await tap(tester, find.text('Cart'));
    await tap(tester, find.text('Place order'));
    await tap(tester, find.text('Yes'));
    expect(find.text('Order placed: O-1001'), findsOneWidget);
    await tap(tester, find.text('OK'));

    final sent = server.sent('POST /orders').single;
    expect(sent['items'], [
      {'product_id': 'soap', 'qty': 3, 'shop_price': '80.00'},
    ]);
    expect(find.text('O-1001'), findsOneWidget);
    await tap(tester, find.text('Cart'));
    expect(find.text('The cart is empty'), findsOneWidget);
  });

  testWidgets('the search and the note are kept between pages', (tester) async {
    await startApp(tester, server, loggedIn: user());
    await tester.enterText(find.byType(TextField), 'soa');
    await settle(tester);
    await tap(tester, find.widgetWithText(FilledButton, 'Add'));
    await tap(tester, find.text('Cart'));
    await tester.enterText(find.byType(TextField), 'before noon');
    await tap(tester, find.text('Products'));

    expect(find.text('soa'), findsOneWidget);
    await tap(tester, find.text('Cart'));
    expect(find.text('before noon'), findsOneWidget);
  });

  testWidgets('a retry after a lost connection sends the same order id', (
    tester,
  ) async {
    await startApp(tester, server, loggedIn: user());
    await tap(tester, find.widgetWithText(FilledButton, 'Add'));
    await tap(tester, find.text('Cart'));

    for (var attempt = 0; attempt < 2; attempt++) {
      await tap(tester, find.text('Place order'));
      await tap(tester, find.text('Yes'));
      expect(find.textContaining('Cannot connect'), findsOneWidget);
    }

    final ids = {
      for (final body in server.sent('POST /orders')) body['client_request_id'],
    };
    expect(server.sent('POST /orders'), hasLength(2));
    expect(ids, hasLength(1));
  });

  testWidgets('shows which cart line has too little stock', (tester) async {
    await startApp(tester, server, loggedIn: user());
    await tap(tester, find.widgetWithText(FilledButton, 'Add'));
    await tap(tester, find.byIcon(Icons.add));
    server.on('POST /orders', {
      'detail': {
        'code': 'cart_problems',
        'items': [
          {'product_id': 'soap', 'reason': 'not_enough_stock', 'stock_qty': 1},
        ],
      },
    }, status: 409);

    await tap(tester, find.text('Cart'));
    await tap(tester, find.text('Place order'));
    await tap(tester, find.text('Yes'));

    expect(find.text('Only 1 left'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Place order'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('a shop sees its debt', (tester) async {
    await startApp(tester, server, loggedIn: user());

    await tap(tester, find.text('Account'));

    expect(find.text('Rs. 20,000.00'), findsOneWidget);
  });

  testWidgets('the admin gives less than ordered and takes part of the money', (
    tester,
  ) async {
    server.on('POST /orders/order-1/deliver', order(status: 'delivered'));
    await startApp(tester, server, loggedIn: user(admin: true));
    await tap(tester, find.text('Nimal Stores'));
    await tap(tester, find.text('Mark delivered'));

    await tap(tester, find.byIcon(Icons.remove));
    expect(find.text('Rs. 160.00'), findsOneWidget);
    await tap(tester, find.text('The other 1 are still in stock'));
    await tap(tester, find.text('Part paid'));
    await tester.enterText(find.byType(TextFormField), '100');
    await settle(tester);
    expect(find.text('Rs. 60.00 stays on credit'), findsOneWidget);
    await tap(tester, find.widgetWithText(FilledButton, 'Mark delivered'));
    await tap(tester, find.text('Yes'));

    expect(server.sent('POST /orders/order-1/deliver').single, {
      'items': [
        {'item_id': 'item-1', 'qty': 2, 'return_rest_to_stock': true},
      ],
      'payment': 'partial',
      'amount': '100.00',
    });
  });

  testWidgets('the admin receives money for the whole account', (tester) async {
    final shop = {
      ...user(),
      'phone': '',
      'address': '',
      'is_active': true,
      'balance': '120000.00',
    };
    server
      ..on('GET /shops', page([shop]))
      ..on('GET /shops/shop-id', shop)
      ..on('GET /shops/shop-id/account', page([], {'balance': '120000.00'}))
      ..on('POST /shops/shop-id/payments', {}, status: 201);
    await startApp(tester, server, loggedIn: user(admin: true));
    await tap(tester, find.text('Shops'));
    await tap(tester, find.text('Nimal Stores'));
    await tap(tester, find.text('Receive money'));

    await tester.enterText(find.byType(TextFormField), '100,000');
    await tap(tester, find.text('Save'));
    expect(
      find.text('Received Rs. 100,000.00 from Nimal Stores?'),
      findsOneWidget,
    );
    await tap(tester, find.text('Yes'));

    final sent = server.sent('POST /shops/shop-id/payments').single;
    expect(sent['amount'], '100000.00');
    expect(sent['client_request_id'], isNotEmpty);
  });
}
