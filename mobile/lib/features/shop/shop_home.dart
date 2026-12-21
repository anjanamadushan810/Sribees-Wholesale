import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/widgets.dart';
import '../account_list.dart';
import '../bills.dart';
import '../orders.dart';
import '../settings_section.dart';
import 'cart.dart';
import 'cart_screen.dart';

class ShopHome extends ConsumerStatefulWidget {
  const ShopHome({super.key});

  @override
  ConsumerState<ShopHome> createState() => _ShopHomeState();
}

class _ShopHomeState extends ConsumerState<ShopHome> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final inCart = ref.watch(cartProvider.select((cart) => cart.lines.length));
    return Scaffold(
      body: SafeArea(
        child: switch (_tab) {
          0 => const ShopProducts(),
          1 => CartScreen(onOrdered: () => setState(() => _tab = 2)),
          2 => const _OrdersAndBills(),
          _ => const AccountList(path: '/me/account', below: SettingsSection()),
        },
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (tab) => setState(() => _tab = tab),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.storefront),
            label: text.products,
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: inCart > 0,
              label: Text('$inCart'),
              child: const Icon(Icons.shopping_cart_outlined),
            ),
            label: text.cart,
          ),
          NavigationDestination(
            icon: const Icon(Icons.receipt_long),
            label: text.orders,
          ),
          NavigationDestination(
            icon: const Icon(Icons.person_outline),
            label: text.account,
          ),
        ],
      ),
    );
  }
}

class _OrdersAndBills extends StatelessWidget {
  const _OrdersAndBills();

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Column(
      children: [
        TabBar(
          tabs: [
            Tab(text: context.text.orders),
            Tab(text: context.text.bills),
          ],
        ),
        const Expanded(child: TabBarView(children: [OrderList(), BillList()])),
      ],
    ),
  );
}

class ShopProducts extends StatefulWidget {
  const ShopProducts({super.key});

  @override
  State<ShopProducts> createState() => _ShopProductsState();
}

class _ShopProductsState extends State<ShopProducts> {
  String _search = '';

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SearchField(onSearch: (value) => setState(() => _search = value)),
      Expanded(
        child: PagedList(
          path: '/products',
          query: {'search': _search},
          parse: Product.fromJson,
          emptyText: context.text.noProducts,
          itemBuilder: (context, product) => ProductRow(product: product),
        ),
      ),
    ],
  );
}

class ProductRow extends ConsumerWidget {
  const ProductRow({super.key, required this.product, this.problem});

  final Product product;
  final String? problem;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = context.text;
    final theme = Theme.of(context);
    final soldOut = product.stock == 0;
    return Opacity(
      opacity: soldOut ? 0.5 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          spacing: 12,
          children: [
            ProductPhoto(path: product.photoUrl),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${product.name} ${product.sizeText}',
                    style: theme.textTheme.titleMedium,
                  ),
                  Text(
                    formatMoney(product.shopPrice),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(text.sellAt(formatMoney(product.mrp))),
                  Text(
                    soldOut
                        ? text.outOfStock
                        : text.inStock('${product.stock}'),
                  ),
                  if (problem != null)
                    Text(
                      problem!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                ],
              ),
            ),
            QuantityPicker(product: product),
          ],
        ),
      ),
    );
  }
}

/// "Add", then − 2 +. Never goes above the stock. Tap the number to type it.
class QuantityPicker extends ConsumerWidget {
  const QuantityPicker({super.key, required this.product});

  final Product product;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final qty = ref.watch(
      cartProvider.select((cart) => cart.lines[product.id]?.qty ?? 0),
    );
    void set(int value) =>
        ref.read(cartProvider.notifier).setQuantity(product, value);

    if (qty == 0) {
      return FilledButton(
        onPressed: product.stock > 0 ? () => set(1) : null,
        child: Text(context.text.add),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filledTonal(
          onPressed: () => set(qty - 1),
          icon: const Icon(Icons.remove),
        ),
        InkWell(
          onTap: () async {
            final typed = await showDialog<int>(
              context: context,
              builder: (_) => _QuantityDialog(qty: qty, stock: product.stock),
            );
            if (typed != null) set(typed);
          },
          child: Container(
            constraints: const BoxConstraints(minWidth: 40, minHeight: 48),
            alignment: Alignment.center,
            child: Text('$qty', style: Theme.of(context).textTheme.titleLarge),
          ),
        ),
        IconButton.filledTonal(
          onPressed: qty < product.stock ? () => set(qty + 1) : null,
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }
}

class _QuantityDialog extends StatefulWidget {
  const _QuantityDialog({required this.qty, required this.stock});

  final int qty, stock;

  @override
  State<_QuantityDialog> createState() => _QuantityDialogState();
}

class _QuantityDialogState extends State<_QuantityDialog> {
  late final _input = TextEditingController(text: '${widget.qty}');
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _done() {
    final value = int.tryParse(_input.text.trim());
    if (value == null || value < 0) {
      setState(() => _error = context.text.errorBadNumber);
    } else if (value > widget.stock) {
      setState(() => _error = context.text.inStock('${widget.stock}'));
    } else {
      Navigator.pop(context, value);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.text.quantity),
    content: TextField(
      controller: _input,
      autofocus: true,
      keyboardType: TextInputType.number,
      onSubmitted: (_) => _done(),
      decoration: InputDecoration(errorText: _error),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.text.cancel),
      ),
      FilledButton(onPressed: _done, child: Text(context.text.ok)),
    ],
  );
}
