import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/session.dart';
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

  void _open(int tab) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _tab = tab);
  }

  /// The products page carries the name of the shop.
  Widget _shopTitle() => Row(
    spacing: 10,
    children: [
      Image.asset(
        'assets/images/logo.png',
        width: 36,
        height: 36,
        excludeFromSemantics: true,
      ),
      Expanded(
        child: Text(
          ref.watch(sessionProvider).value?.shopName ?? '',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final inCart = ref.watch(cartProvider.select((cart) => cart.lines.length));
    return Scaffold(
      appBar: AppBar(
        title: switch (_tab) {
          0 => _shopTitle(),
          1 => Text(text.cart),
          2 => Text(text.orders),
          _ => Text(text.account),
        },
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
      // Products and the cart stay as they were left: the search, the place in
      // the list and the note. The other pages load again every time.
      body: IndexedStack(
        index: _tab.clamp(0, 2),
        children: [
          ShopProducts(onViewCart: () => _open(1)),
          CartScreen(onOrdered: () => _open(2), onBrowse: () => _open(0)),
          switch (_tab) {
            2 => const _OrdersAndBills(),
            3 => const AccountList(path: '/me/account'),
            _ => const SizedBox.shrink(),
          },
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _open,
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
    final faded = soldOut && !inCart ? AppColors.muted : null;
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
                opacity: faded == null ? 1 : 0.5,
                child: ProductPhoto(
                  path: product.photoUrl,
                  name: product.name,
                  size: 64,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      style: theme.titleMedium?.copyWith(color: faded),
                    ),
                    Wrap(
                      spacing: 10,
                      children: [
                        Text(product.sizeText, style: theme.bodySmall),
                        if (inCart)
                          Text(
                            formatMoney(product.shopPrice),
                            style: theme.bodySmall,
                          )
                        else if (!soldOut)
                          Text(
                            text.inStock('${product.stock}'),
                            style: theme.labelMedium?.copyWith(
                              color: product.isLow
                                  ? AppColors.waiting
                                  : AppColors.good,
                            ),
                          ),
                      ],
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
          const SizedBox(height: 8),
          if (problem != null) ErrorNote(problem!),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FitText(
                      formatMoney(lineTotal ?? product.shopPrice),
                      alignment: Alignment.centerLeft,
                      style: theme.titleLarge?.copyWith(color: faded),
                    ),
                    if (!inCart)
                      FitText(
                        text.sellAt(formatMoney(product.mrp)),
                        alignment: Alignment.centerLeft,
                        style: theme.bodySmall,
                      ),
                  ],
                ),
              ),
              if (soldOut && !inCart)
                Pill(text.outOfStock)
              else
                QuantityPicker(product: product),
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
      // Soft, because it is on every card. "View cart" is the main button.
      return FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.brandSoft,
          foregroundColor: AppColors.brand,
        ),
        onPressed: product.stock > 0
            ? () {
                HapticFeedback.selectionClick();
                set(1);
              }
            : null,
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
