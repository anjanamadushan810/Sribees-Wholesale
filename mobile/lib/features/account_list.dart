import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../core/widgets.dart';
import 'bills.dart';

/// What a shop owes, and every bill and payment, newest first.
class AccountList extends StatelessWidget {
  const AccountList({
    super.key,
    required this.path,
    this.below,
    this.onPaymentTap,
  });

  final String path;

  /// Shown between the balance and the list.
  final Widget? below;
  final void Function(AccountEntry payment)? onPaymentTap;

  @override
  Widget build(BuildContext context) => PagedList(
    path: path,
    parse: AccountEntry.fromJson,
    emptyText: context.text.noEntries,
    header: (context, page) => Column(
      children: [
        BalancePanel(balance: parseMoney(page['balance'] as String)),
        ?below,
        const Divider(),
      ],
    ),
    itemBuilder: _entry,
  );

  Widget _entry(BuildContext context, AccountEntry entry) {
    final text = context.text;
    final title = !entry.isBill
        ? text.payment
        : entry.isOldDebt
        ? text.oldDebt
        : entry.billNumber;
    final details = [
      formatDate(entry.at),
      if (entry.note.isNotEmpty) entry.note,
      if (entry.isVoided) text.voided(entry.voidReason),
    ];
    return ListTile(
      leading: Icon(
        entry.isBill ? Icons.receipt_long : Icons.payments_outlined,
        color: entry.isBill ? null : Colors.green.shade800,
      ),
      title: Text(title),
      subtitle: Text(details.join('\n')),
      trailing: Text(
        '${entry.isBill ? '+' : '−'} ${formatMoney(entry.amount)}',
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          decoration: entry.isVoided ? TextDecoration.lineThrough : null,
        ),
      ),
      onTap: entry.isBill
          ? () => context.open<void>(BillScreen(billId: entry.id))
          : onPaymentTap == null || entry.isVoided
          ? null
          : () => onPaymentTap!(entry),
    );
  }
}
