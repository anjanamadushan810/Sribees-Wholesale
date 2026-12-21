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
    emptyIcon: Icons.receipt_long_outlined,
    itemBuilder: (context, bill) => RecordCard(
      title: bill.isOldDebt ? context.text.oldDebt : bill.number,
      details: [context.when(bill.issuedAt)],
      contents: bill.status == 'partly_paid'
          ? context.text.billDue(formatMoney(bill.due))
          : null,
      contentsColor: AppColors.waiting,
      amount: bill.total,
      status: bill.status,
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
      appBar: AppBar(titleSpacing: 4, title: Text(context.text.billTitle)),
      body: Loaded(
        load: () async => Bill.fromJson(await api.get('/bills/$billId')),
        builder: (context, bill) => _details(context, ref, bill),
      ),
    );
  }

  Widget _details(BuildContext context, WidgetRef ref, Bill bill) {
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
                title: bill.isOldDebt ? text.oldDebt : bill.number,
                shopName: bill.shopName,
                status: bill.status,
                rows: [ValueRow(text.billedAt, formatDate(bill.issuedAt))],
              ),
              AppCard(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  children: [
                    if (bill.items.isNotEmpty) ...[
                      ItemRows(items: bill.items),
                      const Divider(),
                      const SizedBox(height: 6),
                    ],
                    ValueRow(text.total, formatMoney(bill.total)),
                    ValueRow(text.paid, formatMoney(bill.paid)),
                    ValueRow(text.due, formatMoney(bill.due), strong: true),
                  ],
                ),
              ),
              if (bill.payments.isNotEmpty) ...[
                SectionTitle(text.payments),
                AppCard(
                  child: Column(
                    children: [
                      for (final payment in bill.payments)
                        ValueRow(
                          formatDate(payment.paidAt),
                          formatMoney(payment.amount),
                          longLabel: true,
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (isAdmin && bill.due > 0)
          BottomBar(
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => showSettleSheet(context, bill),
                child: Text(text.settle),
              ),
            ),
          ),
      ],
    );
  }
}
