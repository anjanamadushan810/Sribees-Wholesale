import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../core/widgets.dart';
import 'admin/payment_sheets.dart';
import 'orders.dart';

class BillList extends StatelessWidget {
  const BillList({super.key, this.shopId});

  final String? shopId;

  @override
  Widget build(BuildContext context) => PagedList(
    path: '/bills',
    query: {'shop_id': shopId},
    parse: Bill.fromJson,
    emptyText: context.text.noBills,
    itemBuilder: (context, bill) => ListTile(
      title: Text(bill.isOldDebt ? context.text.oldDebt : bill.number),
      subtitle: Text(formatDate(bill.issuedAt)),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            formatMoney(bill.total),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          StatusLabel(bill.status),
        ],
      ),
      onTap: () => context.open<void>(BillScreen(billId: bill.id)),
    ),
  );
}

class BillScreen extends ConsumerWidget {
  const BillScreen({super.key, required this.billId});

  final String billId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(apiProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.text.bills)),
      body: Loaded(
        load: () async => Bill.fromJson(await api.get('/bills/$billId')),
        builder: (context, bill) => _details(context, ref, bill),
      ),
    );
  }

  Widget _details(BuildContext context, WidgetRef ref, Bill bill) {
    final text = context.text;
    final isAdmin = ref.watch(sessionProvider).value?.isAdmin ?? false;
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        ListTile(
          title: Text(bill.isOldDebt ? text.oldDebt : bill.number),
          subtitle: Text(bill.shopName),
          trailing: StatusLabel(bill.status),
        ),
        ValueRow(text.billedAt, formatDate(bill.issuedAt)),
        const Divider(),
        if (bill.items.isNotEmpty) ...[
          ItemRows(items: bill.items),
          const Divider(),
        ],
        ValueRow(text.total, formatMoney(bill.total), strong: true),
        ValueRow(text.paid, formatMoney(bill.paid)),
        ValueRow(text.due, formatMoney(bill.due), strong: true),
        if (bill.payments.isNotEmpty) ...[
          const Divider(),
          ListTile(title: Text(text.payments)),
          for (final payment in bill.payments)
            ValueRow(formatDate(payment.paidAt), formatMoney(payment.amount)),
        ],
        if (isAdmin && bill.due > 0)
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton.icon(
              onPressed: () => showSettleSheet(context, bill),
              icon: const Icon(Icons.check_circle_outline),
              label: Text(text.settle),
            ),
          ),
      ],
    );
  }
}
