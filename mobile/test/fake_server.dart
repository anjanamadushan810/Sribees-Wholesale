import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sribees_wholesale/core/api.dart';
import 'package:sribees_wholesale/core/models.dart';
import 'package:sribees_wholesale/core/session.dart';
import 'package:sribees_wholesale/demo/demo_server.dart';
import 'package:sribees_wholesale/main.dart';

typedef Answer = (int status, Object body);

class FakeServer implements HttpClientAdapter {
  final Map<String, Answer Function(Object? body)> routes = {};
  final List<(String route, Object? body)> requests = [];

  void on(String route, Object body, {int status = 200}) =>
      routes[route] = (_) => (status, body);

  List<Json> sent(String route) => [
    for (final (name, body) in requests)
      if (name == route) body! as Json,
  ];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path.replaceFirst('/api/v1', '');
    final route = '${options.method} $path';
    requests.add((route, options.data));
    final answer = routes[route];
    if (answer == null) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'no route for $route',
      );
    }
    final (status, body) = answer(options.data);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class MemorySessionStore implements SessionStore {
  MemorySessionStore([this.value]);

  String? value;

  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String value) async => this.value = value;
  @override
  Future<void> clear() async => value = null;
}

Json user({bool admin = false}) => {
  'id': admin ? 'admin-id' : 'shop-id',
  'username': admin ? 'boss' : 'nimal',
  'role': admin ? 'admin' : 'shop',
  'shop_name': admin ? '' : 'Nimal Stores',
  'owner_name': '',
};

Json page(List<Object> items, [Json extra = const {}]) => {
  'items': items,
  'total': items.length,
  ...extra,
};

Json product({int stock = 3}) => {
  'id': 'soap',
  'name': 'Soap',
  'size_value': '100.00',
  'size_unit': 'g',
  'size_text': '100 g',
  'photo_url': null,
  'shop_price': '80.00',
  'mrp': '100.00',
  'stock_qty': stock,
  'is_active': true,
};

Json order({String status = 'pending'}) => {
  'id': 'order-1',
  'order_no': 1001,
  'shop_id': 'shop-id',
  'shop_name': 'Nimal Stores',
  'status': status,
  'note': '',
  'total': '240.00',
  'created_at': '2026-12-21T04:00:00Z',
  'delivered_at': null,
  'cancelled_at': null,
  'bill': null,
  'items': [
    {
      'id': 'item-1',
      'product_id': 'soap',
      'name': 'Soap',
      'size_text': '100 g',
      'unit_price': '80.00',
      'mrp': '100.00',
      'qty_ordered': 3,
      'qty_delivered': null,
    },
  ],
};

/// Start the real app against the fake server, in English unless told otherwise.
Future<MemorySessionStore> startApp(
  WidgetTester tester,
  FakeServer server, {
  Json? loggedIn,
  String? language = 'en',
  bool demo = false,
  Size size = const Size(411, 914),
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = size * 2;
  // The clock above the app and the system buttons below it.
  tester.view.padding = const FakeViewPadding(top: 48, bottom: 32);
  tester.view.viewPadding = const FakeViewPadding(top: 48, bottom: 32);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  SharedPreferences.setMockInitialValues({'language': ?language});
  final preferences = await SharedPreferences.getInstance();
  final store = MemorySessionStore(
    loggedIn == null ? null : jsonEncode({'token': 't', 'user': loggedIn}),
  );
  final dio = Dio(BaseOptions(baseUrl: 'http://server'))
    ..httpClientAdapter = server;
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        preferencesProvider.overrideWithValue(preferences),
        sessionStoreProvider.overrideWithValue(store),
        if (demo)
          ...demoOverrides(DemoServer(preferences))
        else
          apiProvider.overrideWithValue(Api(dio)),
      ],
      child: const SribeesWholesaleApp(),
    ),
  );
  await settle(tester);
  return store;
}

/// Not pumpAndSettle: a button keeps its spinner while a dialog asks to confirm.
Future<void> settle(WidgetTester tester) async {
  for (var frame = 0; frame < 20; frame++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await settle(tester);
}
