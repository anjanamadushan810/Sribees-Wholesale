import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/widgets.dart';

/// How many orders wait and how much is owed. The pages that show it also work
/// without it, so a failure is not tried again until something changes.
final adminSummaryProvider = FutureProvider.autoDispose<Json>((ref) {
  ref.watch(dataVersionProvider);
  return ref.watch(apiProvider).get('/admin/summary');
}, retry: (_, _) => null);

/// The debt of all shops, above the list of shops.
class AllDebtCard extends ConsumerWidget {
  const AllDebtCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(adminSummaryProvider).value;
    if (summary == null) return const SizedBox.shrink();
    final text = context.text;
    final theme = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            text.allDebt,
            style: theme.bodyLarge?.copyWith(color: AppColors.muted),
          ),
          FitText(
            formatMoney(parseMoney(summary['total_debt'] as String)),
            alignment: Alignment.centerLeft,
            style: theme.headlineMedium,
          ),
          Text(
            '${text.shopsOwing}: ${summary['shops_owing']}',
            style: theme.bodySmall,
          ),
        ],
      ),
    );
  }
}
