import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sribees_wholesale/core/models.dart';
import 'package:sribees_wholesale/l10n/app_localizations.dart';

import 'fake_server.dart';

/// A small business with something in every list.
FakeServer _filledServer() {
  String ago({int days = 0, int hours = 0}) => DateTime.now()
      .toUtc()
      .subtract(Duration(days: days, hours: hours))
      .toIso8601String();

  final products = [
    for (final (id, name, size, price, mrp, stock) in [
      ('milk', 'කිරිපිටි Milk Powder', '400 g', '1050.00', '1150.00', 70),
      ('sauce', 'තක්කාලි සෝස් Tomato Sauce', '400 g', '410.00', '480.00', 0),
      ('tea', 'තේ කොළ Tea', '200 g', '390.00', '450.00', 100),
      ('noodles', 'නූඩ්ල්ස් Noodles', '75 g', '105.00', '130.00', 5),
      ('oil', 'පොල් තෙල් Coconut Oil', '1 l', '820.00', '950.00', 34),
      ('soap', 'සබන් Soap', '100 g', '120.00', '150.00', 138),
      ('online', 'Nail Polish 8ml - Red', '', '96.50', '150.00', 90),
    ])
      {
        ...product(stock: stock),
        'id': id,
        'name': name,
        'size_text': size,
        'shop_price': price,
        'mrp': mrp,
        'is_online': id == 'online',
      },
  ];
  List<Json> items({int? delivered}) => [
    for (final (id, name, price, qty) in [
      ('i1', 'කිරිපිටි Milk Powder', '1050.00', 2),
      ('i2', 'පොල් තෙල් Coconut Oil', '820.00', 6),
    ])
      {
        'id': id,
        'name': name,
        'size_text': '400 g',
        'unit_price': price,
        'qty_ordered': qty,
        'qty_delivered': delivered,
      },
  ];
  final waiting = {
    ...order(),
    'shop_name': 'නිමල් ස්ටෝර්ස්',
    'total': '7020.00',
    'note': 'හවසට එවන්න',
    'created_at': ago(hours: 1),
    'items': items(),
  };
  Json bill(String id, String kind, String status, String paid, String due) => {
    'id': id,
    'bill_no': 1004,
    'kind': kind,
    'shop_name': 'නිමල් ස්ටෝර්ස්',
    'status': status,
    'issued_at': ago(days: 9),
    'total': '27700.00',
    'paid': paid,
    'due': due,
    'items': kind == 'order' ? items(delivered: 2) : <Json>[],
    'payments': [
      {'paid_at': ago(days: 5), 'amount': '20000.00'},
    ],
  };
  final part = bill('part', 'order', 'partly_paid', '20000.00', '7700.00');
  final old = bill('old', 'opening', 'unpaid', '0.00', '27700.00');
  final account = page(
    [
      {
        ...part,
        'type': 'bill',
        'at': ago(days: 9),
        'amount': '27700.00',
        'note': '',
      },
      for (final voided in [false, true])
        {
          'type': 'payment',
          'id': 'payment-$voided',
          'kind': 'account',
          'at': ago(days: 5),
          'amount': '20000.00',
          'note': 'බැංකුවට දැම්මා',
          'voided_at': voided ? ago(days: 4) : null,
          'void_reason': voided ? 'වැරදි ගාණ' : null,
        },
    ],
    {'balance': '1222700.00'},
  );
  final kamal = {
    ...user(),
    'id': 'kamal',
    'username': 'kamal',
    'shop_name': 'Kamal Traders',
    'owner_name': 'Kamal',
    'phone': '070 000 0002',
    'address': 'Kandy',
    'is_active': true,
    'balance': '1222700.00',
  };

  return FakeServer()
    ..routes['POST /auth/login'] = ((body) {
      final admin = (body! as Json)['username'] == 'admin';
      final name = {'shop_name': admin ? '' : 'නිමල් ස්ටෝර්ස්'};
      return (
        200,
        {
          'token': 't',
          'user': {...user(admin: admin), ...name},
        },
      );
    })
    ..on('POST /auth/logout', <String, dynamic>{})
    ..on('GET /products', page(products))
    ..on('GET /orders', page([waiting]))
    ..on('GET /orders/order-1', waiting)
    ..on('POST /orders', waiting, status: 201)
    ..on('GET /bills', page([part, old]))
    ..on('GET /bills/part', part)
    ..on('GET /bills/old', old)
    ..on('GET /me/account', account)
    ..on('GET /shops', page([kamal]))
    ..on('GET /shops/kamal', kamal)
    ..on('GET /shops/kamal/account', account)
    ..on('POST /shops/kamal/payments', <String, dynamic>{}, status: 201)
    ..on('GET /admin/summary', {
      'pending_orders': 1,
      'total_debt': '1222700.00',
      'shops_owing': 1,
    });
}

/// Opens every page with example answers. Anything that does not fit on the
/// screen makes the test fail. With SCREENSHOTS set to a folder, it also saves
/// a picture of each page there.
void main() {
  final folder = Platform.environment['SCREENSHOTS'];

  setUpAll(() async {
    // Tests use square letters unless the real fonts are loaded.
    final fonts = jsonDecode(await rootBundle.loadString('FontManifest.json'));
    for (final family in (fonts as List).cast<Map<String, dynamic>>()) {
      final loader = FontLoader(family['family'] as String);
      for (final font in (family['fonts'] as List)) {
        loader.addFont(rootBundle.load((font as Map)['asset'] as String));
      }
      await loader.load();
    }
  });

  for (final (name, size, scale, keyboard, language) in [
    ('phone', const Size(360, 780), 1.0, 0.0, 'si'),
    ('phone-en', const Size(360, 780), 1.0, 0.0, 'en'),
    ('small', const Size(320, 640), 1.4, 260.0, 'si'),
    ('small-en', const Size(320, 640), 1.4, 260.0, 'en'),
  ]) {
    testWidgets('every page fits: $name', (tester) async {
      final text = lookupAppText(Locale(language));
      var number = 0;

      Future<void> page(String title) async {
        await settle(tester);
        expect(tester.takeException(), isNull, reason: title);
        if (folder == null) return;
        final layer = tester.binding.renderViews.first.debugLayer!;
        final file =
            '$folder/$name-${'${++number}'.padLeft(2, '0')}-$title.png';
        await tester.runAsync(() async {
          final image = await (layer as OffsetLayer).toImage(
            Offset.zero & tester.view.physicalSize,
          );
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          File(file)
            ..createSync(recursive: true)
            ..writeAsBytesSync(png!.buffer.asUint8List());
        });
      }

      Future<void> back() async {
        tester.state<NavigatorState>(find.byType(Navigator).first).pop();
        await settle(tester);
      }

      /// A page with inputs must also fit above the keyboard.
      Future<void> formPage(String title) async {
        await page(title);
        if (keyboard == 0) return;
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 2);
        await page('$title-keyboard');
        tester.view.resetViewInsets();
        await settle(tester);
      }

      Future<void> logIn(String login) async {
        await tester.enterText(find.byType(TextFormField).first, login);
        await tester.enterText(find.byType(TextFormField).last, 'secret-1');
        await tap(tester, find.widgetWithText(FilledButton, text.login));
      }

      Future<void> openTab(String label) => tap(
        tester,
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );

      await startApp(
        tester,
        _filledServer(),
        language: language,
        size: size,
        textScale: scale,
      );
      await tester.runAsync(
        () => precacheImage(
          const AssetImage('assets/images/logo.png'),
          tester.element(find.byType(Scaffold)),
        ),
      );
      await formPage('login');
      await tap(tester, find.widgetWithText(FilledButton, text.login));
      await page('login-empty');

      // The shop.
      await logIn('nimal');
      await page('products');
      await tap(tester, find.widgetWithText(FilledButton, text.add).first);
      await tap(tester, find.byIcon(Icons.add).first);
      await page('products-with-cart');
      await tap(tester, find.text('2'));
      await formPage('quantity');
      await back();
      await openTab(text.cart);
      await formPage('cart');
      await tap(tester, find.widgetWithText(FilledButton, text.placeOrder));
      await page('confirm');
      await tap(tester, find.text(text.yes));
      await page('order-placed');
      await tap(tester, find.text(text.ok));
      await page('orders');
      await tap(tester, find.textContaining('O-').first);
      await page('order');
      await back();
      await openTab(text.cart);
      await page('cart-empty');
      await openTab(text.orders);
      await tap(tester, find.widgetWithText(Tab, text.bills));
      await page('bills');
      await tap(tester, find.textContaining('B-').first);
      await page('bill');
      await back();
      await openTab(text.account);
      await page('account');
      await tap(tester, find.byIcon(Icons.settings_outlined));
      await page('settings');
      await tap(tester, find.text(text.changePassword));
      await formPage('change-password');
      await back();
      await tap(tester, find.text(text.logout));
      await tap(tester, find.text(text.yes));

      // The admin.
      await logIn('admin');
      await page('admin-orders');
      await tap(tester, find.textContaining('O-').first);
      await page('admin-order');
      await tap(tester, find.widgetWithText(FilledButton, text.deliver));
      await page('deliver');
      await tap(tester, find.byIcon(Icons.remove).first);
      await tap(tester, find.text(text.paidPartial));
      await formPage('deliver-part');
      await tester.enterText(find.byType(TextFormField), '1234567.50');
      await tap(tester, find.widgetWithText(FilledButton, text.deliver));
      await page('deliver-confirm');
      await tap(tester, find.text(text.cancel));
      await back();
      await back();
      await openTab(text.shops);
      await page('admin-shops');
      await tap(tester, find.byType(FloatingActionButton));
      await formPage('new-shop');
      await back();
      await tap(tester, find.text('Kamal Traders'));
      await page('admin-shop');
      await tap(tester, find.text(text.receiveMoney));
      await formPage('receive-money');
      await tester.enterText(find.byType(TextFormField), '5000');
      await tap(tester, find.widgetWithText(FilledButton, text.save));
      await tap(tester, find.text(text.yes));
      await tap(tester, find.text(text.payment).first);
      await formPage('void-payment');
      await back();
      // Back to the top of the list.
      await tester.dragFrom(const Offset(160, 300), const Offset(0, 1500));
      await settle(tester);
      await tap(tester, find.byIcon(Icons.more_vert));
      await page('shop-menu');
      await tap(tester, find.text(text.editShop));
      await formPage('edit-shop');
      await back();
      await tap(tester, find.byIcon(Icons.more_vert));
      await tap(tester, find.text(text.resetPassword));
      await formPage('reset-password');
      await back();
      await tap(tester, find.widgetWithText(Tab, text.bills));
      await tap(tester, find.text(text.oldDebt).first);
      await page('admin-bill');
      await tap(tester, find.widgetWithText(FilledButton, text.settle));
      await formPage('settle');
      await back();
      await back();
      await back();
      await openTab(text.products);
      await page('admin-products');
      await tap(tester, find.byType(FloatingActionButton));
      await formPage('new-product');
      await back();
      await tap(tester, find.textContaining('Milk Powder'));
      await page('edit-product');
      await tap(tester, find.text(text.changeStock));
      await formPage('change-stock');
      await back();
      await back();
      await openTab(text.more);
      await page('admin-more');
    });
  }
}
