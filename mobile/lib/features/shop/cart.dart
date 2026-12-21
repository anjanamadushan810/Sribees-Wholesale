import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';

/// Why the server refused a line of the cart.
enum CartProblem { stock, price, unavailable }

class CartLine {
  const CartLine(this.product, this.qty, [this.problem]);

  final Product product;
  final int qty;
  final CartProblem? problem;

  int get total => product.shopPrice * qty;
}

class Cart {
  const Cart(this.lines, this.requestId);

  final Map<String, CartLine> lines;

  /// The same cart keeps its id, so sending it twice makes one order.
  final String requestId;

  int get total => lines.values.fold(0, (sum, line) => sum + line.total);
  bool get hasBlockingProblem => lines.values.any(
    (line) =>
        line.problem == CartProblem.unavailable ||
        line.qty > line.product.stock,
  );
}

class CartController extends Notifier<Cart> {
  static const _uuid = Uuid();

  String get _key => 'cart_${ref.read(sessionProvider).value?.id}';

  @override
  Cart build() {
    ref.watch(sessionProvider.select((session) => session.value?.id));
    final saved = ref.read(preferencesProvider).getString(_key);
    if (saved != null) {
      try {
        final json = jsonDecode(saved) as Json;
        return Cart({
          for (final line in json['lines'] as List)
            (line as Json)['product']['id'] as String: CartLine(
              Product.fromJson(line['product'] as Json),
              line['qty'] as int,
            ),
        }, json['request_id'] as String);
      } on Object {
        // Saved by an older version of the app: start with an empty cart.
      }
    }
    return Cart(const {}, _uuid.v4());
  }

  void setQuantity(Product product, int qty) {
    final lines = {...state.lines};
    if (qty <= 0) {
      lines.remove(product.id);
    } else {
      lines[product.id] = CartLine(product, qty);
    }
    _save(lines);
  }

  /// Send the cart. Problems from the server are marked on the lines.
  Future<Order> placeOrder(String note) async {
    final cart = state;
    try {
      final json = await ref.read(apiProvider).post('/orders', {
        'client_request_id': cart.requestId,
        'note': note,
        'items': [
          for (final line in cart.lines.values)
            {
              'product_id': line.product.id,
              'qty': line.qty,
              'shop_price': line.product.json['shop_price'],
            },
        ],
      });
      _save(const {});
      ref.read(dataVersionProvider.notifier).changed();
      return Order.fromJson(json);
    } on ApiException catch (error) {
      if (error.code == 'cart_problems') _markProblems(error.details);
      rethrow;
    }
  }

  void _markProblems(Json details) {
    final lines = {...state.lines};
    for (final item in details['items'] as List) {
      final problem = item as Json;
      final line = lines[problem['product_id']];
      if (line == null) continue;
      lines[line.product.id] = switch (problem['reason']) {
        'not_enough_stock' => CartLine(
          line.product.copyWith(stock: problem['stock_qty'] as int),
          line.qty,
          CartProblem.stock,
        ),
        'price_changed' => CartLine(
          line.product.copyWith(shopPrice: problem['shop_price'] as String),
          line.qty,
          CartProblem.price,
        ),
        _ => CartLine(line.product, line.qty, CartProblem.unavailable),
      };
    }
    _save(lines);
  }

  void _save(Map<String, CartLine> lines) {
    state = Cart(lines, _uuid.v4());
    ref
        .read(preferencesProvider)
        .setString(
          _key,
          jsonEncode({
            'request_id': state.requestId,
            'lines': [
              for (final line in lines.values)
                {'product': line.product.json, 'qty': line.qty},
            ],
          }),
        );
  }
}

final cartProvider = NotifierProvider<CartController, Cart>(CartController.new);
