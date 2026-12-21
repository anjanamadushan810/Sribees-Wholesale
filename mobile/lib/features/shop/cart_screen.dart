import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/widgets.dart';
import '../../l10n/app_localizations.dart';
import 'cart.dart';
import 'shop_home.dart';

class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({
    super.key,
    required this.onOrdered,
    required this.onBrowse,
  });

  final VoidCallback onOrdered, onBrowse;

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
      _note.clear();
      widget.onOrdered();
      await showDone(
        context,
        text.orderPlaced(order.number),
        formatMoney(order.total),
      );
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
    if (cart.lines.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          child: EmptyState(
            icon: Icons.shopping_cart_outlined,
            title: text.cartEmpty,
            hint: text.cartEmptyHint,
            action: FilledButton(
              onPressed: widget.onBrowse,
              child: Text(text.startShopping),
            ),
          ),
        ),
      );
    }
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              for (final line in cart.lines.values)
                ProductRow(
                  key: ValueKey(line.product.id),
                  product: line.product,
                  problem: _problem(text, line),
                  lineTotal: line.total,
                  onRemove: () => ref
                      .read(cartProvider.notifier)
                      .setQuantity(line.product, 0),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: TextField(
                  controller: _note,
                  maxLength: 500,
                  minLines: 1,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: text.noteOptional,
                    counterText: '',
                    prefixIcon: const Icon(Icons.edit_note),
                  ),
                ),
              ),
            ],
          ),
        ),
        BottomBar(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ValueRow(text.total, formatMoney(cart.total), strong: true),
              const SizedBox(height: 6),
              ActionButton(
                label: text.placeOrder,
                onPressed: cart.hasBlockingProblem ? null : _order,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
