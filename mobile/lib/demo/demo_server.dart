import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../core/format.dart';
import '../core/models.dart';
import 'demo_data.dart';

/// Only true in a build made with --dart-define=DEMO=true.
const isDemoBuild = bool.fromEnvironment('DEMO');

/// The server inside the phone, in a demo build. Null in the real app.
final demoServerProvider = Provider<DemoServer?>((ref) => null);

class _Refused implements Exception {
  const _Refused(this.status, this.code, [this.details = const {}]);

  final int status;
  final String code;
  final Json details;
}

/// Answers like the real backend, but keeps everything on this phone.
///
/// It exists to try the app without a server. The rules follow
/// backend/app/services; passwords here are examples and are not protected.
class DemoServer implements HttpClientAdapter {
  DemoServer(this._preferences) {
    final saved = _preferences.getString(_key);
    if (saved == null) {
      reset();
    } else {
      _data = jsonDecode(saved) as Json;
    }
  }

  static const _key = 'demo_data';
  static const _uuid = Uuid();
  static const _tables = [
    'users',
    'products',
    'orders',
    'bills',
    'payments',
    'allocations',
  ];

  final SharedPreferences _preferences;
  late Json _data;

  /// Moves the clock back while the example history is made.
  Duration timeShift = Duration.zero;

  void reset() {
    _data = {
      for (final table in _tables) table: <dynamic>[],
      'sessions': <String, dynamic>{},
      'next_number': 1001,
    };
    fillWithExamples(this);
    _save();
  }

  void _save() => _preferences.setString(_key, jsonEncode(_data));

  Json get _sessions => _data['sessions'] as Json;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    var body = options.data;
    if (body is FormData) {
      // The upload stream was already used, so read a copy.
      final file = body.files.single.value.clone();
      final bytes = [await for (final part in file.finalize()) ...part];
      body = {'photo_url': 'data:image/jpeg;base64,${base64Encode(bytes)}'};
    }
    final header = options.headers['Authorization'] as String?;
    final token = header?.split(' ').last;
    var status = 200;
    Object? answer;
    try {
      answer = call(
        options.method,
        options.path.replaceFirst('/api/v1', ''),
        userId: _sessions[token] as String?,
        token: token,
        query: options.queryParameters,
        body: body is Json ? body : const {},
      );
      if (options.method != 'GET') _save();
    } on _Refused catch (refused) {
      status = refused.status;
      answer = {
        'detail': {'code': refused.code, ...refused.details},
      };
    }
    return ResponseBody.fromString(
      jsonEncode(answer),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}

  // ---------------------------------------------------------------- requests

  Object? call(
    String method,
    String path, {
    String? userId,
    String? token,
    Json query = const {},
    Json body = const {},
  }) {
    if (path == '/auth/login') return _login(body);
    final user = userId == null ? null : _find('users', userId);
    if (user == null || user['is_active'] != true) {
      throw const _Refused(401, 'login_required');
    }
    final isAdmin = user['role'] == 'admin';
    void needAdmin() {
      if (!isAdmin) throw const _Refused(403, 'admin_only');
    }

    Json own(Json row) => isAdmin || row['shop_id'] == user['id']
        ? row
        : throw const _Refused(404, 'not_found');

    switch ((method, path.substring(1).split('/'))) {
      case ('POST', ['auth', 'logout']):
        _sessions.remove(token);
        return null;
      case ('POST', ['auth', 'change-password']):
        if (user['password'] != body['current_password']) {
          throw const _Refused(400, 'wrong_password');
        }
        _setPassword(user, body['new_password'] as String);
        return _startSession(user);

      case ('GET', ['products']):
        final all = isAdmin && query['include_inactive'] == true;
        final rows = _rows('products').where(
          (p) =>
              (all || p['is_active'] == true) &&
              _matches(query['search'], [p['name']]),
        );
        return _page(_sorted(rows, 'name'), query);
      case ('POST', ['products']):
        needAdmin();
        return _repeated('products', body) ??
            _add('products', {
              ...body,
              'size_text': _sizeText(body),
              'photo_url': null,
              'is_active': true,
            });
      case ('PATCH', ['products', final id]) ||
          ('PUT', ['products', final id, 'photo']):
        needAdmin();
        final product = _get('products', id)..addAll(body);
        return product..['size_text'] = _sizeText(product);
      case ('POST', ['products', final id, 'stock']):
        needAdmin();
        final product = _get('products', id);
        final requestId = body['client_request_id'];
        if (requestId != null && product['last_stock_change'] == requestId) {
          return product;
        }
        final stock = (product['stock_qty'] as int) + (body['change'] as int);
        if (stock < 0) throw const _Refused(409, 'not_enough_stock');
        return product
          ..['stock_qty'] = stock
          ..['last_stock_change'] = requestId;

      case ('GET', ['shops']):
        needAdmin();
        return _page(_shops(query['search']), query);
      case ('POST', ['shops']):
        needAdmin();
        return _addShop(body);
      case ('GET', ['shops', final id]):
        needAdmin();
        return _shopOut(_get('users', id));
      case ('PATCH', ['shops', final id]):
        needAdmin();
        return _shopOut(_get('users', id)..addAll(body));
      case ('POST', ['shops', final id, 'reset-password']):
        needAdmin();
        _setPassword(_get('users', id), body['password'] as String);
        return null;
      case ('GET', ['shops', final id, 'account']):
        needAdmin();
        return _account(id, query);
      case ('GET', ['me', 'account']):
        return _account(_id(user), query);
      case ('POST', ['shops', final id, 'payments']):
        needAdmin();
        return _payOnce(id, body, () => parseMoney(body['amount'] as String));

      case ('GET', ['orders']):
        final orders = _ofShop('orders', user, query).where(
          (o) => query['status'] == null || o['status'] == query['status'],
        );
        return _page(orders.map(_orderOut).toList(), query);
      case ('POST', ['orders']):
        if (isAdmin) throw const _Refused(403, 'shop_only');
        return _orderOut(_placeOrder(user, body));
      case ('GET', ['orders', final id]):
        return _orderOut(own(_get('orders', id)));
      case ('POST', ['orders', final id, 'cancel']):
        needAdmin();
        final order = _pending(id);
        for (final item in _items(order)) {
          _changeStock(item, item['qty_ordered'] as int);
        }
        order['status'] = 'cancelled';
        order['cancelled_at'] = _now();
        return _orderOut(order);
      case ('POST', ['orders', final id, 'deliver']):
        needAdmin();
        return _orderOut(_deliver(_pending(id), body));

      case ('GET', ['bills']):
        final bills = _ofShop('bills', user, query);
        return _page(bills.map(_billOut).toList(), query);
      case ('GET', ['bills', final id]):
        return _billOut(own(_get('bills', id)));
      case ('POST', ['bills', final id, 'settle']):
        needAdmin();
        return _settle(_get('bills', id), body);

      case ('POST', ['payments', final id, 'void']):
        needAdmin();
        return _void(_get('payments', id), body['reason'] as String);
      case ('GET', ['admin', 'summary']):
        needAdmin();
        return _summary();
    }
    throw const _Refused(404, 'not_found');
  }

  // ------------------------------------------------------------------ tables

  Iterable<Json> _rows(String table) => (_data[table] as List).cast<Json>();

  String _id(Json row) => row['id'] as String;

  Json? _find(String table, String id) =>
      _rows(table).where((row) => row['id'] == id).firstOrNull;

  Json _get(String table, String id) =>
      _find(table, id) ?? (throw const _Refused(404, 'not_found'));

  /// What an earlier copy of this request made.
  Json? _repeated(String table, Json body) {
    final requestId = body['client_request_id'];
    if (requestId == null) return null;
    return _rows(table)
        .where((row) => row['client_request_id'] == requestId)
        .firstOrNull;
  }

  Json _add(String table, Json values) {
    final row = <String, dynamic>{
      'id': _uuid.v4(),
      'created_at': _now(),
      ...values,
    };
    (_data[table] as List).add(row);
    return row;
  }

  String _now() => DateTime.now().toUtc().subtract(timeShift).toIso8601String();

  int _nextNumber() {
    final number = _data['next_number'] as int;
    _data['next_number'] = number + 1;
    return number;
  }

  bool _matches(Object? search, List<Object?> values) {
    final text = values.join(' ').toLowerCase();
    return '${search ?? ''}'.toLowerCase().split(' ').every(text.contains);
  }

  List<Json> _sorted(Iterable<Json> rows, String key) =>
      rows.toList()
        ..sort((a, b) => (a[key] as String).compareTo(b[key] as String));

  /// Rows of one shop, newest first. The admin may choose the shop or see all.
  Iterable<Json> _ofShop(String table, Json user, Json query) {
    final shopId = user['role'] == 'admin' ? query['shop_id'] : user['id'];
    return _sorted(
      _rows(table).where((row) => shopId == null || row['shop_id'] == shopId),
      'created_at',
    ).reversed;
  }

  Json _page(List<Json> rows, Json query) => {
    'items': rows
        .skip(query['offset'] as int? ?? 0)
        .take(query['limit'] as int? ?? 50)
        .toList(),
    'total': rows.length,
  };

  // ------------------------------------------------------------------- users

  Json _login(Json body) {
    final username = (body['username'] as String).trim().toLowerCase();
    final matching = _rows('users').where((u) => u['username'] == username);
    final user = matching.firstOrNull;
    if (user == null || user['password'] != body['password']) {
      throw const _Refused(401, 'wrong_login');
    }
    if (user['is_active'] != true) {
      throw const _Refused(403, 'account_disabled');
    }
    return _startSession(user);
  }

  Json _startSession(Json user) {
    final token = _uuid.v4();
    _sessions[token] = user['id'];
    return {'token': token, 'user': _userOut(user)};
  }

  void _setPassword(Json user, String password) {
    if (password.length < (user['role'] == 'admin' ? 8 : 6)) {
      throw const _Refused(422, 'bad_password');
    }
    user['password'] = password;
    _sessions.removeWhere((_, id) => id == user['id']);
  }

  Json addUser(Json values) => _add('users', {
    'shop_name': '',
    'owner_name': '',
    'phone': '',
    'address': '',
    'is_active': true,
    ...values,
  });

  Json _addShop(Json body) {
    final username = (body['username'] as String).trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9._-]{3,30}$').hasMatch(username)) {
      throw const _Refused(422, 'bad_username');
    }
    if (_rows('users').any((u) => u['username'] == username)) {
      throw const _Refused(409, 'username_taken');
    }
    if ((body['password'] as String).length < 6) {
      throw const _Refused(422, 'bad_password');
    }
    final values = <String, dynamic>{
      ...body,
      'username': username,
      'role': 'shop',
    };
    final oldDebt = values.remove('opening_balance') as String?;
    final shop = addUser(values);
    if (oldDebt != null) _addBill(_id(shop), parseMoney(oldDebt));
    return _shopOut(shop);
  }

  Json _userOut(Json user) => {...user}..remove('password');

  Json _shopOut(Json user) => {
    ..._userOut(user),
    'balance': _signed(_balance(_id(user))),
  };

  List<Json> _shops(Object? search) {
    final shops = _rows('users').where(
      (u) =>
          u['role'] == 'shop' &&
          _matches(search, [u['shop_name'], u['owner_name'], u['username']]),
    );
    final sorted = shops.toList()
      ..sort((a, b) => _balance(_id(b)).compareTo(_balance(_id(a))));
    return sorted.map(_shopOut).toList();
  }

  // ------------------------------------------------------------------ orders

  String _sizeText(Json product) {
    final size = num.parse(product['size_value'] as String);
    final short = size == size.roundToDouble() ? size.round() : size;
    return '$short ${product['size_unit']}';
  }

  Iterable<Json> _items(Json order) => (order['items'] as List).cast<Json>();

  void _changeStock(Json item, int change) {
    final product = _get('products', item['product_id'] as String);
    product['stock_qty'] = (product['stock_qty'] as int) + change;
  }

  Json? _cartProblem(Json line) {
    final product = _find('products', line['product_id'] as String);
    if (product == null || product['is_active'] != true) {
      return {'reason': 'unavailable'};
    }
    if ((line['qty'] as int) > (product['stock_qty'] as int)) {
      return {'reason': 'not_enough_stock', 'stock_qty': product['stock_qty']};
    }
    if (line['shop_price'] != product['shop_price']) {
      return {'reason': 'price_changed', 'shop_price': product['shop_price']};
    }
    return null;
  }

  Json _placeOrder(Json shop, Json body) {
    final existing = _repeated('orders', body);
    if (existing != null) return existing;

    final lines = (body['items'] as List).cast<Json>();
    final problems = [
      for (final line in lines)
        if (_cartProblem(line) case final problem?)
          {'product_id': line['product_id'], ...problem},
    ];
    if (problems.isNotEmpty) {
      throw _Refused(409, 'cart_problems', {'items': problems});
    }

    final items = <Json>[];
    for (final line in lines) {
      final product = _get('products', line['product_id'] as String);
      final item = <String, dynamic>{
        'id': _uuid.v4(),
        'product_id': product['id'],
        'name': product['name'],
        'size_text': product['size_text'],
        'unit_price': product['shop_price'],
        'mrp': product['mrp'],
        'qty_ordered': line['qty'],
        'qty_delivered': null,
      };
      _changeStock(item, -(line['qty'] as int));
      items.add(item);
    }
    return _add('orders', {
      'order_no': _nextNumber(),
      'shop_id': shop['id'],
      'status': 'pending',
      'note': body['note'] ?? '',
      'client_request_id': body['client_request_id'],
      'delivered_at': null,
      'cancelled_at': null,
      'items': items,
    });
  }

  Json _pending(String id) {
    final order = _get('orders', id);
    if (order['status'] != 'pending') {
      throw const _Refused(409, 'order_closed');
    }
    return order;
  }

  Json _deliver(Json order, Json body) {
    final given = {
      for (final line in (body['items'] as List).cast<Json>())
        line['item_id']: line,
    };
    if (given.values.every((line) => line['qty'] == 0)) {
      throw const _Refused(409, 'nothing_delivered');
    }
    for (final item in _items(order)) {
      final line = given[item['id']]!;
      item['qty_delivered'] = line['qty'];
      if (line['return_rest_to_stock'] == true) {
        _changeStock(item, (item['qty_ordered'] as int) - (line['qty'] as int));
      }
    }
    order['status'] = 'delivered';
    order['delivered_at'] = _now();

    final shopId = order['shop_id'] as String;
    final bill = _addBill(shopId, _orderTotal(order), order: order);
    final amount = switch (body['payment']) {
      'full' => _due(bill),
      'partial' => parseMoney(body['amount'] as String),
      _ => 0,
    };
    if (amount > 0) _addPayment(shopId, amount, bill: bill);
    return order;
  }

  int _orderTotal(Json order) {
    var total = 0;
    for (final item in _items(order)) {
      final qty = (item['qty_delivered'] ?? item['qty_ordered']) as int;
      total += parseMoney(item['unit_price'] as String) * qty;
    }
    return total;
  }

  String _shopName(Json row) =>
      _get('users', row['shop_id'] as String)['shop_name'] as String;

  Json _orderOut(Json order) {
    final bills = _rows('bills').where((b) => b['order_id'] == order['id']);
    return {
      ...order,
      'shop_name': _shopName(order),
      'total': moneyForApi(_orderTotal(order)),
      'bill': bills.firstOrNull,
    };
  }

  // ------------------------------------------------------------------- money

  int _sum(Iterable<Json> rows, [String key = 'amount']) =>
      rows.fold(0, (sum, row) => sum + parseMoney(row[key] as String));

  int _balance(String shopId) {
    final bills = _rows('bills').where((b) => b['shop_id'] == shopId);
    return _sum(bills, 'total') - _sum(_validPayments(shopId));
  }

  Iterable<Json> _validPayments(String shopId) =>
      _rows('payments')
          .where((p) => p['shop_id'] == shopId && p['voided_at'] == null);

  String _signed(int cents) =>
      '${cents < 0 ? '-' : ''}${moneyForApi(cents.abs())}';

  int _due(Json bill) =>
      parseMoney(bill['total'] as String) -
      _sum(_rows('allocations').where((a) => a['bill_id'] == bill['id']));

  int _left(Json payment) =>
      parseMoney(payment['amount'] as String) -
      _sum(_rows('allocations').where((a) => a['payment_id'] == payment['id']));

  /// Without an order it is debt from before the app.
  Json _addBill(String shopId, int total, {Json? order}) {
    final bill = _add('bills', {
      'bill_no': _nextNumber(),
      'kind': order == null ? 'opening' : 'order',
      'shop_id': shopId,
      'order_id': order?['id'],
      'issued_at': _now(),
      'total': moneyForApi(total),
    });
    _applyCredit(shopId);
    return bill;
  }

  void _allocate(Json payment, Json bill) {
    final amount = min(_left(payment), _due(bill));
    if (amount <= 0) return;
    _add('allocations', {
      'payment_id': payment['id'],
      'bill_id': bill['id'],
      'amount': moneyForApi(amount),
    });
  }

  Json _addPayment(
    String shopId,
    int amount, {
    Json? bill,
    Json body = const {},
  }) {
    final payment = _add('payments', {
      'shop_id': shopId,
      'amount': moneyForApi(amount),
      'kind': bill == null ? 'account' : 'bill',
      'note': body['note'] ?? '',
      'paid_at': body['paid_at'] ?? _now(),
      'client_request_id': body['client_request_id'],
      'voided_at': null,
      'void_reason': null,
    });
    if (bill != null) _allocate(payment, bill);
    _applyCredit(shopId);
    return payment;
  }

  /// Repeating a request does not count the money twice.
  Json _payOnce(
    String shopId,
    Json body,
    int Function() amount, {
    Json? bill,
  }) =>
      _repeated('payments', body) ??
      _addPayment(shopId, amount(), bill: bill, body: body);

  Json _settle(Json bill, Json body) {
    _payOnce(bill['shop_id'] as String, body, () {
      final due = _due(bill);
      if (due == 0) throw const _Refused(409, 'bill_already_paid');
      if (due != parseMoney(body['amount'] as String)) {
        throw const _Refused(409, 'amount_changed');
      }
      return due;
    }, bill: bill);
    return _billOut(bill);
  }

  Json _void(Json payment, String reason) {
    if (payment['voided_at'] != null) {
      throw const _Refused(409, 'already_voided');
    }
    payment['voided_at'] = _now();
    payment['void_reason'] = reason;
    (_data['allocations'] as List).removeWhere(
      (part) => (part as Json)['payment_id'] == payment['id'],
    );
    _applyCredit(payment['shop_id'] as String);
    return payment;
  }

  /// Money that is not on a bill yet goes to the oldest unpaid bills.
  void _applyCredit(String shopId) {
    final bills = _sorted(
      _rows('bills').where((b) => b['shop_id'] == shopId),
      'issued_at',
    );
    for (final payment in _sorted(_validPayments(shopId), 'paid_at')) {
      for (final bill in bills) {
        _allocate(payment, bill);
      }
    }
  }

  Json _billOut(Json bill) {
    final total = parseMoney(bill['total'] as String);
    final due = _due(bill);
    final orderId = bill['order_id'] as String?;
    final perPayment = <String, int>{};
    for (final part in _rows('allocations')) {
      if (part['bill_id'] != bill['id']) continue;
      final paymentId = part['payment_id'] as String;
      perPayment[paymentId] =
          (perPayment[paymentId] ?? 0) + parseMoney(part['amount'] as String);
    }
    return {
      ...bill,
      'shop_name': _shopName(bill),
      'paid': moneyForApi(total - due),
      'due': moneyForApi(due),
      'status': due == 0
          ? 'paid'
          : due < total
          ? 'partly_paid'
          : 'unpaid',
      'items': orderId == null ? const [] : _get('orders', orderId)['items'],
      'payments': _sorted([
        for (final MapEntry(:key, :value) in perPayment.entries)
          {
            'payment_id': key,
            'paid_at': _get('payments', key)['paid_at'],
            'amount': moneyForApi(value),
          },
      ], 'paid_at'),
    };
  }

  Json _account(String shopId, Json query) {
    final entries = [
      for (final bill in _rows('bills'))
        if (bill['shop_id'] == shopId)
          {
            ...bill,
            'type': 'bill',
            'at': bill['issued_at'],
            'amount': bill['total'],
            'note': '',
          },
      for (final payment in _rows('payments'))
        if (payment['shop_id'] == shopId)
          {...payment, 'type': 'payment', 'at': payment['paid_at']},
    ];
    return {
      ..._page(_sorted(entries, 'at').reversed.toList(), query),
      'balance': _signed(_balance(shopId)),
    };
  }

  Json _summary() {
    final debts = [
      for (final shop in _rows('users'))
        if (_balance(_id(shop)) > 0) _balance(_id(shop)),
    ];
    final pending = _rows('orders').where((o) => o['status'] == 'pending');
    return {
      'pending_orders': pending.length,
      'total_debt': moneyForApi(debts.fold(0, (sum, debt) => sum + debt)),
      'shops_owing': debts.length,
    };
  }
}
