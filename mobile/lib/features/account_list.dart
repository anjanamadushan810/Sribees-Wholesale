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
    this.above,
    this.below,
    this.balanceAction,
    this.onPaymentTap,
  });

  final String path;

  /// Shown before and after the balance.
  final Widget? above, below;

  /// A button inside the balance box.
  final Widget? balanceAction;
  final void Function(AccountEntry payment)? onPaymentTap;

  @override
  Widget build(BuildContext context) => PagedList(
    path: path,
    parse: AccountEntry.fromJson,
    emptyText: context.text.noEntries,
    emptyIcon: Icons.receipt_long_outlined,
    header: (context, page) => Column(
      children: [
        ?above,
        BalancePanel(
          balance: parseMoney(page['balance'] as String),
          action: balanceAction,
        ),
        ?below,
        SectionTitle(context.text.history),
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
    final theme = Theme.of(context).textTheme;
    final onTap = entry.isBill
        ? () => context.open<void>(BillScreen(billId: entry.id))
        : onPaymentTap == null || entry.isVoided
        ? null
        : () => onPaymentTap!(entry);
    return AppCard(
      padding: const EdgeInsets.all(12),
      onTap: onTap,
      child: Row(
        spacing: 10,
        children: [
          if (entry.isBill)
            const IconTile(
              Icons.receipt_long_outlined,
              color: AppColors.muted,
              background: AppColors.neutralSoft,
            )
          else
            const IconTile(
              Icons.payments_outlined,
              color: AppColors.good,
              background: AppColors.goodSoft,
            ),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.titleMedium),
                    Text(context.when(entry.at), style: theme.bodySmall),
                    if (entry.note.isNotEmpty)
                      Text(entry.note, style: theme.bodySmall),
                    if (entry.isVoided)
                      Text(
                        text.voided(entry.voidReason),
                        style: theme.bodySmall?.copyWith(
                          color: AppColors.error,
                        ),
                      ),
                  ],
                ),
                Text(
                  '${entry.isBill ? '+' : '−'} ${formatMoney(entry.amount)}',
                  style: theme.titleMedium?.copyWith(
                    color: entry.isBill || entry.isVoided
                        ? null
                        : AppColors.good,
                    decoration: entry.isVoided
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
