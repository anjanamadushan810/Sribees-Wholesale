import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sribees_wholesale/core/api.dart';
import 'package:sribees_wholesale/core/models.dart';
import 'package:sribees_wholesale/demo/demo_data.dart';
import 'package:sribees_wholesale/demo/demo_server.dart';

import 'fake_server.dart';

void main() {
  group('demo server', () {
    late SharedPreferences preferences;
    late Api admin, nimal;

    Future<Api> logIn(DemoServer server, int login) async {
      final api = Api(Dio()..httpClientAdapter = server);
      final answer = await api.post('/auth/login', {
        'username': demoLogins[login].username,
        'password': demoLogins[login].password,
      });
      return api..token = answer['token'] as String;
    }

    Future<Json> first(
      Api api,
      String path, [
      Map<String, Object?> query = const {},
    ]) async => ((await api.get(path, query))['items'] as List).first as Json;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      preferences = await SharedPreferences.getInstance();
      final server = DemoServer(preferences);
      admin = await logIn(server, 0);
      nimal = await logIn(server, 1);
    });

    test('every example adds up', () async {
      // 50 × 120 + 10 × 1050 = 16,500 and 20 × 390 + 40 × 85 = 11,200.
      expect((await nimal.get('/me/account'))['balance'], '7700.00');
      final bills = (await nimal.get('/bills'))['items'] as List;
      expect(
        [for (final bill in bills.cast<Json>()) (bill['status'], bill['due'])],
        [('partly_paid', '7700.00'), ('paid', '0.00')],
      );
      expect(await admin.get('/admin/summary'), {
        'pending_orders': 2,
        'total_debt': '22700.00',
        'shops_owing': 2,
      });
    });

    test('settles, voids and pays ahead like the real server', () async {
      Future<Object?> balance() async =>
          (await first(admin, '/shops', {'search': 'nimal'}))['balance'];
      final shop = await first(admin, '/shops', {'search': 'nimal'});
      final bill = await first(nimal, '/bills');
      for (var time = 0; time < 2; time++) {
        final settled = await admin.post('/bills/${bill['id']}/settle', {
          'amount': '7700.00',
          'client_request_id': 'a',
        });
        expect(settled['status'], 'paid');
      }
      final extra = await admin.post('/shops/${shop['id']}/payments', {
        'amount': '500.00',
        'client_request_id': 'b',
      });
      expect(await balance(), '-500.00');

      await admin.post('/payments/${extra['id']}/void', {'reason': 'x'});

      expect(await balance(), '0.00');
    });

    test('refuses more than the stock, and admin work by a shop', () async {
      final noodles = await first(nimal, '/products', {'search': 'noodles'});
      final cart = {
        'client_request_id': 'c',
        'items': [
          {
            'product_id': noodles['id'],
            'qty': 6,
            'shop_price': noodles['shop_price'],
          },
        ],
      };
      Matcher refused(String code) =>
          throwsA(isA<ApiException>().having((e) => e.code, 'code', code));

      await expectLater(nimal.post('/orders', cart), refused('cart_problems'));
      await expectLater(nimal.get('/shops'), refused('admin_only'));
    });

    test('keeps changes and photos after a restart', () async {
      final product = await first(admin, '/products');
      final path = '/products/${product['id']}';
      for (var time = 0; time < 2; time++) {
        await admin.post('$path/stock', {
          'change': 7,
          'client_request_id': 'd',
        });
      }
      await admin.put(
        '$path/photo',
        FormData.fromMap({
          'file': MultipartFile.fromBytes([1, 2, 3], filename: 'p.jpg'),
        }),
      );

      final again = await logIn(DemoServer(preferences), 0);

      final saved = await first(again, '/products');
      expect(saved['stock_qty'], (product['stock_qty'] as int) + 7);
      expect(saved['photo_url'], 'data:image/jpeg;base64,AQID');
    });
  });

  testWidgets('a shop orders and the admin delivers, in one phone', (
    tester,
  ) async {
    Future<void> logIn(String name) async {
      await tap(tester, find.text(name));
      await tap(tester, find.widgetWithText(FilledButton, 'Log in'));
    }

    await startApp(tester, FakeServer(), demo: true);
    await logIn('Shop: kamal');
    await tap(tester, find.widgetWithText(FilledButton, 'Add').first);
    await tap(tester, find.text('Cart'));
    await tap(tester, find.text('Place order'));
    await tap(tester, find.text('Yes'));
    await tap(tester, find.text('OK'));
    expect(find.text('To deliver'), findsNWidgets(2));
    await tap(tester, find.text('Account'));
    await tap(tester, find.byIcon(Icons.settings_outlined));
    await tap(tester, find.text('Log out'));
    await tap(tester, find.text('Yes'));

    await logIn('Admin: admin');
    await tap(tester, find.text('Kamal Traders').first);
    await tap(tester, find.text('Mark delivered'));
    await tap(tester, find.text('On credit'));
    await tap(tester, find.widgetWithText(FilledButton, 'Mark delivered'));
    await tap(tester, find.text('Yes'));

    expect(find.text('View bill'), findsOneWidget);
  });

  testWidgets('the real app shows no demo logins', (tester) async {
    await startApp(tester, FakeServer());

    expect(find.textContaining('admin123'), findsNothing);
    expect(find.text('Reset demo data'), findsNothing);
  });
}
