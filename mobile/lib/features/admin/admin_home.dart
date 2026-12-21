import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/widgets.dart';
import '../orders.dart';
import '../settings_section.dart';
import 'products.dart';
import 'shops.dart';

class AdminHome extends StatefulWidget {
  const AdminHome({super.key});

  @override
  State<AdminHome> createState() => _AdminHomeState();
}

class _AdminHomeState extends State<AdminHome> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    return Scaffold(
      appBar: AppBar(
        title: Text(switch (_tab) {
          0 => text.orders,
          1 => text.shops,
          2 => text.products,
          _ => text.more,
        }),
      ),
      body: switch (_tab) {
        0 => const _Orders(),
        1 => const AdminShops(),
        2 => const AdminProducts(),
        _ => const _More(),
      },
      floatingActionButton: switch (_tab) {
        1 => FloatingActionButton.extended(
          onPressed: () => context.open<void>(const ShopForm()),
          icon: const Icon(Icons.person_add_alt),
          label: Text(text.newShop),
        ),
        2 => FloatingActionButton.extended(
          onPressed: () => context.open<void>(const ProductForm()),
          icon: const Icon(Icons.add),
          label: Text(text.newProduct),
        ),
        _ => null,
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (tab) => setState(() => _tab = tab),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.receipt_long_outlined),
            selectedIcon: const Icon(Icons.receipt_long),
            label: text.orders,
          ),
          NavigationDestination(
            icon: const Icon(Icons.storefront_outlined),
            selectedIcon: const Icon(Icons.storefront),
            label: text.shops,
          ),
          NavigationDestination(
            icon: const Icon(Icons.inventory_2_outlined),
            selectedIcon: const Icon(Icons.inventory_2),
            label: text.products,
          ),
          NavigationDestination(icon: const Icon(Icons.menu), label: text.more),
        ],
      ),
    );
  }
}

class _Orders extends StatelessWidget {
  const _Orders();

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Column(
      children: [
        AppTabBar(
          labels: [
            context.text.toDeliver,
            context.text.delivered,
            context.text.cancelled,
          ],
        ),
        const Expanded(
          child: TabBarView(
            children: [
              OrderList(status: 'pending', showShop: true),
              OrderList(status: 'delivered', showShop: true),
              OrderList(status: 'cancelled', showShop: true),
            ],
          ),
        ),
      ],
    ),
  );
}

class _More extends ConsumerWidget {
  const _More();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = context.text;
    final api = ref.watch(apiProvider);
    return Loaded<Json>(
      load: () => api.get('/admin/summary'),
      builder: (context, summary) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          SectionTitle(text.summary),
          AppCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  text.allDebt,
                  style: Theme.of(context).textTheme.bodyLarge
                      ?.copyWith(color: AppColors.muted),
                ),
                FitText(
                  formatMoney(parseMoney(summary['total_debt'] as String)),
                  alignment: Alignment.centerLeft,
                  style: Theme.of(context).textTheme.headlineMedium
                      ?.copyWith(fontSize: 32),
                ),
                const SizedBox(height: 10),
                const Divider(),
                const SizedBox(height: 6),
                ValueRow(
                  text.shopsOwing,
                  '${summary['shops_owing']}',
                  longLabel: true,
                ),
                ValueRow(
                  text.pendingOrders,
                  '${summary['pending_orders']}',
                  longLabel: true,
                ),
              ],
            ),
          ),
          SectionTitle(text.settings),
          const SettingsSection(),
        ],
      ),
    );
  }
}
