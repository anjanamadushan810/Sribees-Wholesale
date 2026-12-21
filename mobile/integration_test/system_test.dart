import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sribees_wholesale/core/api.dart';
import 'package:sribees_wholesale/core/models.dart';
import 'package:sribees_wholesale/features/quantity_dialog.dart';
import 'package:sribees_wholesale/features/shop/shop_home.dart';
import 'package:sribees_wholesale/l10n/app_localizations.dart';
import 'package:sribees_wholesale/main.dart' as app;

/// The whole system: this app on an Android phone, the real server and a real
/// PostgreSQL. It needs a server with an empty database and this admin.
const _admin = (username: 'admin', password: 'system-test-1');
const _shop = (username: 'nimal', password: 'nimal-test');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized().framePolicy =
      LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('one order, from an empty shop to a settled bill', (
    tester,
  ) async {
    final text = lookupAppText(const Locale('en'));

    Future<void> see(Finder finder) async {
      for (var wait = 0; wait < 150 && finder.evaluate().isEmpty; wait++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(finder, findsWidgets);
    }

    Future<void> pause() => tester.pump(const Duration(milliseconds: 700));

    Future<void> tap(Finder finder) async {
      await see(finder);
      await pause(); // pages slide in
      await tester.ensureVisible(finder);
      await pause();
      await tester.tap(finder);
      await pause();
    }

    Future<void> press(String label) =>
        tap(find.widgetWithText(FilledButton, label).last);

    Future<void> openTab(String label) => tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(label),
      ),
    );

    Future<void> fill(List<String> values) async {
      await see(find.byType(TextFormField));
      await pause();
      for (final (index, value) in values.indexed) {
        await tester.enterText(find.byType(TextFormField).at(index), value);
      }
      await pause();
    }

    Future<void> logIn(({String username, String password}) user) async {
      await see(find.widgetWithText(FilledButton, text.login));
      await fill([user.username, user.password]);
      await press(text.login);
    }

    Future<void> logOut() async {
      await tap(find.text(text.logout));
      await tap(find.text(text.yes));
      await see(find.widgetWithText(FilledButton, text.login));
    }

    Future<void> back() async {
      await tap(find.byType(BackButton));
    }

    /// Asks the server directly, so the screen cannot fool the test.
    final server = Api(Dio(BaseOptions(baseUrl: apiBaseUrl)));
    server.token =
        (await server.post('/auth/login', {
              'username': _admin.username,
              'password': _admin.password,
            }))['token']
            as String;
    Future<Map<String, int>> stock() async => {
      for (final item in (await server.get('/products'))['items'] as List)
        (item as Json)['name'] as String: item['stock_qty'] as int,
    };
    Future<Json> shopAccount() async =>
        ((await server.get('/shops'))['items'] as List).single as Json;

    await app.main();
    await tap(find.text('English'));

    // The admin adds two products and a shop with an old debt.
    await logIn(_admin);
    await openTab(text.products);
    for (final (name, amount, price, mrp) in [
      ('Soap', '10', '80.50', '100'),
      ('Milk', '20', '50.25', '60'),
    ]) {
      await tap(find.byType(FloatingActionButton));
      await fill([name, '100', amount, price, mrp]);
      await press(text.save);
      await see(find.text(name));
    }
    await openTab(text.shops);
    await tap(find.byType(FloatingActionButton));
    await fill([
      'Nimal Stores',
      'Nimal',
      '070 000 0001',
      'Gampaha',
      _shop.username,
      _shop.password,
      '5000',
    ]);
    await press(text.save);
    await see(find.text('Nimal Stores'));
    expect(await stock(), {'Soap': 10, 'Milk': 20});
    expect((await shopAccount())['balance'], '5000.00');
    await openTab(text.more);
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await logOut();

    // The shop orders 3 soap (typed) and 2 milk (with the + button).
    await logIn(_shop);
    Finder inRow(String product, Finder what) => find.descendant(
      of: find.widgetWithText(ProductRow, product),
      matching: what,
    );
    await tap(inRow('Soap', find.widgetWithText(FilledButton, text.add)));
    await tap(inRow('Soap', find.text('1')));
    await tester.enterText(
      find.descendant(
        of: find.byType(QuantityDialog),
        matching: find.byType(TextField),
      ),
      '3',
    );
    await tap(find.text(text.ok));
    await tap(inRow('Milk', find.widgetWithText(FilledButton, text.add)));
    await tap(inRow('Milk', find.byIcon(Icons.add)));
    await see(find.text('Rs. 342.00')); // 3 x 80.50 + 2 x 50.25
    await openTab(text.cart);
    await press(text.placeOrder);
    await tap(find.text(text.yes));
    await tap(find.text(text.ok));
    await see(find.text(text.statusPending));
    expect(await stock(), {'Soap': 7, 'Milk': 18});
    expect((await shopAccount())['balance'], '5000.00');
    await openTab(text.account);
    await see(find.text('Rs. 5,000.00'));
    await tap(find.byIcon(Icons.settings_outlined));
    await logOut();

    // The admin gives 2 soap instead of 3 and takes 100.
    await logIn(_admin);
    await tap(find.text('Nimal Stores'));
    await press(text.deliver);
    await see(find.text(text.checkQuantities));
    await tap(find.byIcon(Icons.remove).last);
    await tap(find.text(text.restInStock('1')));
    await tap(find.text(text.paidPartial));
    await fill(['100']);
    await see(find.text(text.staysOnCredit('Rs. 161.50')));
    await press(text.deliver);
    await tap(find.text(text.yes));
    await see(find.text(text.viewBill));
    expect(await stock(), {'Soap': 8, 'Milk': 18});
    expect((await shopAccount())['balance'], '5161.50');
    await back();

    // 5,000 pays the old debt. The bill is settled. The 5,000 was a mistake.
    await openTab(text.shops);
    await tap(find.text('Nimal Stores'));
    await see(find.text('Rs. 5,161.50'));
    await press(text.receiveMoney);
    await fill(['5,000']);
    await press(text.save);
    await tap(find.text(text.yes));
    await see(find.text('Rs. 161.50'));
    expect((await shopAccount())['balance'], '161.50');
    await tap(find.widgetWithText(Tab, text.bills));
    await tap(find.textContaining('B-').first);
    await press(text.settle);
    await press(text.save);
    await tap(find.text(text.yes));
    await see(find.text(text.billPaid));
    expect((await shopAccount())['balance'], '0.00');
    await back();
    await tap(find.widgetWithText(Tab, text.account));
    await see(find.text(text.noDebt));
    await tap(find.text('− Rs. 5,000.00'));
    await fill(['typed twice']);
    await press(text.voidPayment);
    await see(find.text(text.voided('typed twice')));
    expect((await shopAccount())['balance'], '5000.00');
    await back();
    await openTab(text.more);
    await see(find.text('Rs. 5,000.00'));
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await logOut();

    // The shop sees the same debt, also after the app was closed.
    await logIn(_shop);
    await see(find.text('Soap'));
    await tester.pumpWidget(const SizedBox());
    await app.main();
    await see(find.text('Soap'));
    await openTab(text.account);
    await see(find.text('Rs. 5,000.00'));
    await see(find.text('− Rs. 161.50'));

    // A stopped account is logged out at the next request.
    await server.patch('/shops/${(await shopAccount())['id']}', {
      'is_active': false,
    });
    await openTab(text.orders);
    await see(find.widgetWithText(FilledButton, text.login));
  }, timeout: const Timeout(Duration(minutes: 12)));
}
