import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/widgets.dart';
import '../account_list.dart';
import '../bills.dart';
import '../orders.dart';
import '../quantity_dialog.dart';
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
      appBar: AppBar(
        title: Text(switch (_tab) {
          0 => text.products,
          1 => text.cart,
          2 => text.orders,
          _ => text.account,
        }),
        actions: [
          if (_tab == 3)
            IconButton(
              tooltip: text.settings,
              onPressed: () => context.open<void>(const SettingsScreen()),
              icon: const Icon(Icons.settings_outlined),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: switch (_tab) {
        0 => ShopProducts(onViewCart: () => setState(() => _tab = 1)),
        1 => CartScreen(
          onOrdered: () => setState(() => _tab = 2),
          onBrowse: () => setState(() => _tab = 0),
        ),
        2 => const _OrdersAndBills(),
        _ => const AccountList(path: '/me/account'),
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (tab) => setState(() => _tab = tab),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.storefront_outlined),
            selectedIcon: const Icon(Icons.storefront),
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
            icon: const Icon(Icons.receipt_long_outlined),
            selectedIcon: const Icon(Icons.receipt_long),
            label: text.orders,
          ),
          NavigationDestination(
            icon: const Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: const Icon(Icons.account_balance_wallet),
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
        AppTabBar(labels: [context.text.orders, context.text.bills]),
        const Expanded(child: TabBarView(children: [OrderList(), BillList()])),
      ],
    ),
  );
}

class ShopProducts extends StatefulWidget {
  const ShopProducts({super.key, required this.onViewCart});

  final VoidCallback onViewCart;

  @override
  State<ShopProducts> createState() => _ShopProductsState();
}

class _ShopProductsState extends State<ShopProducts> {
  String _search = '';

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SearchField(
        hint: context.text.searchProducts,
        onSearch: (value) => setState(() => _search = value),
      ),
      Expanded(
        child: PagedList(
          path: '/products',
          query: {'search': _search},
          parse: Product.fromJson,
          emptyText: context.text.noProducts,
          emptyIcon: Icons.search_off,
          itemBuilder: (context, product) => ProductRow(product: product),
        ),
      ),
      _CartBar(onTap: widget.onViewCart),
    ],
  );
}

/// What is in the cart so far, and the way to it.
class _CartBar extends ConsumerWidget {
  const _CartBar({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    if (cart.lines.isEmpty) return const SizedBox.shrink();
    final text = context.text;
    final theme = Theme.of(context).textTheme;
    return BottomBar(
      child: Row(
        spacing: 12,
        children: [
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text.itemsInCart('${cart.lines.length}'),
                  style: theme.bodySmall,
                ),
                FitText(
                  formatMoney(cart.total),
                  alignment: Alignment.centerLeft,
                  style: theme.titleLarge,
                ),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: FilledButton(
              onPressed: onTap,
              child: Text(text.viewCart, textAlign: TextAlign.center),
            ),
          ),
        ],
      ),
    );
  }
}

class ProductRow extends ConsumerWidget {
  const ProductRow({
    super.key,
    required this.product,
    this.problem,
    this.lineTotal,
    this.onRemove,
  });

  final Product product;
  final String? problem;

  /// Only in the cart.
  final int? lineTotal;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = context.text;
    final theme = Theme.of(context).textTheme;
    final soldOut = product.stock == 0;
    final inCart = lineTotal != null;
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Opacity(
                opacity: soldOut ? 0.5 : 1,
                child: ProductPhoto(
                  path: product.photoUrl,
                  size: inCart ? 64 : 84,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      style: theme.titleMedium?.copyWith(
                        color: soldOut ? AppColors.muted : null,
                      ),
                    ),
                    Text(product.sizeText, style: theme.bodySmall),
                    FitText(
                      formatMoney(product.shopPrice),
                      alignment: Alignment.centerLeft,
                      style: inCart
                          ? theme.bodyLarge?.copyWith(color: AppColors.muted)
                          : theme.titleLarge?.copyWith(
                              color: soldOut ? AppColors.muted : null,
                            ),
                    ),
                    if (!inCart)
                      Text(
                        text.sellAt(formatMoney(product.mrp)),
                        style: theme.bodySmall,
                      ),
                  ],
                ),
              ),
              if (onRemove != null)
                IconButton(
                  tooltip: text.remove,
                  onPressed: onRemove,
                  icon: const Icon(
                    Icons.delete_outline,
                    color: AppColors.muted,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (problem != null) ErrorNote(problem!),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: lineTotal != null
                    ? FitText(
                        formatMoney(lineTotal!),
                        alignment: Alignment.centerLeft,
                        style: theme.titleLarge,
                      )
                    : Align(
                        alignment: Alignment.centerLeft,
                        child: soldOut
                            ? Pill(text.outOfStock)
                            : Pill.good(text.inStock('${product.stock}')),
                      ),
              ),
              if (!soldOut || inCart) QuantityPicker(product: product),
            ],
          ),
        ],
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
    return QuantityStepper(
      value: qty,
      onLess: () => set(qty - 1),
      onMore: qty < product.stock ? () => set(qty + 1) : null,
      onTapValue: () async {
        final typed = await showDialog<int>(
          context: context,
          builder: (_) => QuantityDialog(qty: qty, most: product.stock),
        );
        if (typed != null) set(typed);
      },
    );
  }
}
