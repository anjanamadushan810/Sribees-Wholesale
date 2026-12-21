import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/widgets.dart';
import '../../l10n/app_localizations.dart';
import 'cart.dart';
import 'shop_home.dart';

class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key, required this.onOrdered});

  final VoidCallback onOrdered;

  @override
  ConsumerState<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends ConsumerState<CartScreen> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _order() async {
    final text = context.text;
    final total = formatMoney(ref.read(cartProvider).total);
    if (!await confirm(context, text.placeOrderConfirm(total))) return;
    try {
      final order = await ref
          .read(cartProvider.notifier)
          .placeOrder(_note.text.trim());
      if (!mounted) return;
      context.showMessage(text.orderPlaced(order.number));
      widget.onOrdered();
    } on ApiException catch (error) {
      if (error.code != 'cart_problems') rethrow;
      if (mounted) context.showMessage(text.cartNeedsChanges);
    }
  }

  static String? _problem(AppText text, CartLine line) =>
      switch (line.problem) {
        CartProblem.stock => text.problemStock('${line.product.stock}'),
        CartProblem.price => text.problemPrice(
          formatMoney(line.product.shopPrice),
        ),
        CartProblem.unavailable => text.problemUnavailable,
        null => null,
      };

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final cart = ref.watch(cartProvider);
    if (cart.lines.isEmpty) return Center(child: Text(text.cartEmpty));
    return Column(
      children: [
        Expanded(
          child: ListView(
            children: [
              for (final line in cart.lines.values)
                Dismissible(
                  key: ValueKey(line.product.id),
                  background: ColoredBox(
                    color: Theme.of(context).colorScheme.errorContainer,
                    child: Center(child: Text(text.remove)),
                  ),
                  onDismissed: (_) => ref
                      .read(cartProvider.notifier)
                      .setQuantity(line.product, 0),
                  child: Column(
                    children: [
                      ProductRow(
                        product: line.product,
                        problem: _problem(text, line),
                      ),
                      ValueRow(text.total, formatMoney(line.total)),
                      const Divider(),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  controller: _note,
                  maxLength: 500,
                  decoration: InputDecoration(labelText: text.note),
                ),
              ),
            ],
          ),
        ),
        Material(
          elevation: 8,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ValueRow(text.total, formatMoney(cart.total), strong: true),
                ActionButton(
                  label: text.placeOrder,
                  onPressed: cart.hasBlockingProblem ? null : _order,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
