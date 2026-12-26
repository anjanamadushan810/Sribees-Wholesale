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
  const OrderList({
    super.key,
    this.status,
    this.shopId,
    this.showShop = false,
    this.onRefresh,
  });

  final String? status, shopId;
  final bool showShop;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) => PagedList(
    path: '/orders',
    query: {'status': status, 'shop_id': shopId},
    parse: Order.fromJson,
    emptyText: context.text.noOrders,
    emptyIcon: Icons.receipt_long_outlined,
    onRefresh: onRefresh,
    itemBuilder: (context, order) => RecordCard(
      title: showShop ? order.shopName : order.number,
      details: [if (showShop) order.number, context.when(order.createdAt)],
      contents: [
        for (final item in order.items)
          // Spaces that do not break keep the number with its product.
          '${item.name}\u00A0×\u00A0${item.delivered ?? item.ordered}',
      ].join(', '),
      amount: order.total,
      // A list of one status does not repeat it on every card.
      status: status == null ? order.status : null,
      onTap: () => context.open<void>(OrderScreen(orderId: order.id)),
    ),
  );
}

/// One order or bill in a list.
class RecordCard extends StatelessWidget {
  const RecordCard({
    super.key,
    required this.title,
    required this.details,
    required this.amount,
    required this.onTap,
    this.contents,
    this.contentsColor,
    this.status,
  });

  final String title;

  /// One more line: what was ordered, or what is left to pay.
  final String? contents;
  final Color? contentsColor;
  final String? status;
  final List<String> details;
  final int amount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.titleMedium),
                    Text(details.join('  •  '), style: theme.bodySmall),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.muted),
            ],
          ),
          if (contents case final contents? when contents.isNotEmpty)
            Text(
              contents,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: contentsColor == null
                  ? theme.bodyMedium
                  : theme.titleSmall?.copyWith(color: contentsColor),
            ),
          if (status case final status?)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 6,
              children: [
                StatusLabel(status),
                Text(formatMoney(amount), style: theme.titleLarge),
              ],
            )
          else
            FitText(formatMoney(amount), style: theme.titleLarge),
        ],
      ),
    );
  }
}

/// The top of an order or a bill: which one, whose, when, and its status.
class RecordHeader extends StatelessWidget {
  const RecordHeader({
    super.key,
    required this.title,
    required this.shopName,
    required this.status,
    required this.rows,
  });

  final String title, shopName, status;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 6,
            children: [
              Text(title, style: theme.headlineSmall),
              StatusLabel(status),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            shopName,
            style: theme.bodyLarge?.copyWith(color: AppColors.muted),
          ),
          const SizedBox(height: 10),
          const Divider(),
          const SizedBox(height: 6),
          ...rows,
        ],
      ),
    );
  }
}

class ItemRows extends StatelessWidget {
  const ItemRows({super.key, required this.items});

  final List<OrderItem> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, item) in items.indexed) ...[
          if (index > 0) const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.name, style: theme.titleMedium),
                      if (item.sizeText.isNotEmpty)
                        Text(item.sizeText, style: theme.bodySmall),
                      Text(
                        '${item.delivered ?? item.ordered} × '
                        '${formatMoney(item.unitPrice)}',
                        style: theme.bodyMedium?.copyWith(
                          color: AppColors.muted,
                        ),
                      ),
                      if (item.delivered != null &&
                          item.delivered != item.ordered)
                        Text(
                          context.text.orderedAndGiven(
                            '${item.ordered}',
                            '${item.delivered}',
                          ),
                          style: theme.titleSmall?.copyWith(
                            color: AppColors.waiting,
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: FitText(
                    formatMoney(item.total),
                    style: theme.titleMedium,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class OrderScreen extends ConsumerWidget {
  const OrderScreen({super.key, required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(apiProvider);
    return Scaffold(
      appBar: AppBar(titleSpacing: 4, title: Text(context.text.orderTitle)),
      body: Loaded(
        load: () async => Order.fromJson(await api.get('/orders/$orderId')),
        builder: (context, order) => _details(context, ref, order),
      ),
    );
  }

  Widget _details(BuildContext context, WidgetRef ref, Order order) {
    final text = context.text;
    final isAdmin = ref.watch(sessionProvider).value?.isAdmin ?? false;
    return Column(
      children: [
        Expanded(
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: 16),
            children: [
              RecordHeader(
                title: order.number,
                shopName: order.shopName,
                status: order.status,
                rows: [
                  ValueRow(text.orderedAt, formatDate(order.createdAt)),
                  if (order.deliveredAt != null)
                    ValueRow(text.deliveredAt, formatDate(order.deliveredAt!)),
                  if (order.cancelledAt != null)
                    ValueRow(text.cancelledAt, formatDate(order.cancelledAt!)),
                ],
              ),
              if (order.note.isNotEmpty)
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        text.note,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      Text(order.note),
                    ],
                  ),
                ),
              AppCard(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                child: Column(
                  children: [
                    ItemRows(items: order.items),
                    const Divider(),
                    const SizedBox(height: 6),
                    ValueRow(
                      text.total,
                      formatMoney(order.total),
                      strong: true,
                    ),
                  ],
                ),
              ),
              if (isAdmin && order.status == 'pending')
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: ActionButton(
                    label: text.cancelOrder,
                    icon: Icons.block,
                    secondary: true,
                    onPressed: () async {
                      if (!await confirm(
                        context,
                        text.cancelOrderConfirm,
                        danger: true,
                      )) {
                        return;
                      }
                      await ref
                          .read(apiProvider)
                          .post('/orders/${order.id}/cancel');
                      ref.read(dataVersionProvider.notifier).changed();
                    },
                  ),
                ),
            ],
          ),
        ),
        if (order.billId != null)
          BottomBar(
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () =>
                    context.open<void>(BillScreen(billId: order.billId!)),
                child: Text(text.viewBill),
              ),
            ),
          ),
        if (isAdmin && order.status == 'pending')
          BottomBar(
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () =>
                    context.open<void>(DeliverScreen(order: order)),
                child: Text(text.deliver),
              ),
            ),
          ),
      ],
    );
  }
}
