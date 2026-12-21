import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../core/widgets.dart';
import 'admin/deliver_screen.dart';
import 'bills.dart';

class OrderList extends StatelessWidget {
  const OrderList({super.key, this.status, this.shopId, this.showShop = false});

  final String? status, shopId;
  final bool showShop;

  @override
  Widget build(BuildContext context) => PagedList(
    path: '/orders',
    query: {'status': status, 'shop_id': shopId},
    parse: Order.fromJson,
    emptyText: context.text.noOrders,
    itemBuilder: (context, order) => ListTile(
      title: Text(showShop ? order.shopName : order.number),
      subtitle: Text(
        [if (showShop) order.number, formatDate(order.createdAt)].join('  '),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            formatMoney(order.total),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          StatusLabel(order.status),
        ],
      ),
      onTap: () => context.open<void>(OrderScreen(orderId: order.id)),
    ),
  );
}

class ItemRows extends StatelessWidget {
  const ItemRows({super.key, required this.items});

  final List<OrderItem> items;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final item in items)
        ListTile(
          title: Text('${item.name} ${item.sizeText}'),
          subtitle: Text(
            [
              '${item.delivered ?? item.ordered} × ${formatMoney(item.unitPrice)}',
              if (item.delivered != null && item.delivered != item.ordered)
                context.text.orderedAndGiven(
                  '${item.ordered}',
                  '${item.delivered}',
                ),
            ].join('\n'),
          ),
          trailing: Text(formatMoney(item.total)),
        ),
    ],
  );
}

class OrderScreen extends ConsumerWidget {
  const OrderScreen({super.key, required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(apiProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.text.orders)),
      body: Loaded(
        load: () async => Order.fromJson(await api.get('/orders/$orderId')),
        builder: (context, order) => _details(context, ref, order),
      ),
    );
  }

  Widget _details(BuildContext context, WidgetRef ref, Order order) {
    final text = context.text;
    final isAdmin = ref.watch(sessionProvider).value?.isAdmin ?? false;
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        ListTile(
          title: Text(order.number),
          subtitle: Text(order.shopName),
          trailing: StatusLabel(order.status),
        ),
        ValueRow(text.orderedAt, formatDate(order.createdAt)),
        if (order.deliveredAt != null)
          ValueRow(text.deliveredAt, formatDate(order.deliveredAt!)),
        if (order.cancelledAt != null)
          ValueRow(text.cancelledAt, formatDate(order.cancelledAt!)),
        if (order.note.isNotEmpty)
          ListTile(title: Text(text.note), subtitle: Text(order.note)),
        const Divider(),
        ItemRows(items: order.items),
        const Divider(),
        ValueRow(text.total, formatMoney(order.total), strong: true),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (order.billId != null)
                OutlinedButton(
                  onPressed: () =>
                      context.open<void>(BillScreen(billId: order.billId!)),
                  child: Text(text.viewBill),
                ),
              if (isAdmin && order.status == 'pending') ...[
                FilledButton.icon(
                  onPressed: () =>
                      context.open<void>(DeliverScreen(order: order)),
                  icon: const Icon(Icons.local_shipping_outlined),
                  label: Text(text.deliver),
                ),
                ActionButton(
                  label: text.cancelOrder,
                  secondary: true,
                  onPressed: () async {
                    if (!await confirm(context, text.cancelOrderConfirm)) {
                      return;
                    }
                    await ref
                        .read(apiProvider)
                        .post('/orders/${order.id}/cancel');
                    ref.read(dataVersionProvider.notifier).changed();
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
