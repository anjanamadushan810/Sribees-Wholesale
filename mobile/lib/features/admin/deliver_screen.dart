import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/widgets.dart';
import '../../l10n/app_localizations.dart';
import '../quantity_dialog.dart';

/// The admin enters what was really given and the money taken.
class DeliverScreen extends ConsumerStatefulWidget {
  const DeliverScreen({super.key, required this.order});

  final Order order;

  @override
  ConsumerState<DeliverScreen> createState() => _DeliverScreenState();
}

class _DeliverScreenState extends ConsumerState<DeliverScreen> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  late final Map<String, int> _given = {
    for (final item in widget.order.items) item.id: item.ordered,
  };
  final Set<String> _restInStock = {};
  String? _payment;

  int get _total => widget.order.items.fold(
    0,
    (sum, item) => sum + item.unitPrice * _given[item.id]!,
  );

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final text = context.text;
    if (_total == 0) throw const ApiException('nothing_delivered');
    final partial = _payment == 'partial';
    final hint = partial ? _compareWithBill(text) : null;
    final sure = await confirm(
      context,
      text.deliverConfirm(formatMoney(_total)),
      danger: _tooMuch,
      details: [
        ValueRow(text.moneyTaken, switch (_payment) {
          'full' => text.paidFull,
          'none' => text.paidNone,
          _ => formatMoney(parseTypedMoney(_amount.text)!),
        }, strong: true),
        if (hint != null)
          Text(hint, textAlign: TextAlign.center, style: _hintStyle),
      ],
    );
    if (!sure) return;
    await ref.read(apiProvider).post('/orders/${widget.order.id}/deliver', {
      'items': [
        for (final item in widget.order.items)
          {
            'item_id': item.id,
            'qty': _given[item.id],
            'return_rest_to_stock':
                _given[item.id]! < item.ordered &&
                _restInStock.contains(item.id),
          },
      ],
      'payment': _payment,
      if (partial) 'amount': moneyForApi(parseTypedMoney(_amount.text)!),
    });
    ref.read(dataVersionProvider.notifier).changed();
    if (!mounted) return;
    context.showMessage(text.orderDelivered);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final theme = Theme.of(context).textTheme;
    return FormPage(
      title: text.deliverTitle,
      formKey: _form,
      padding: const EdgeInsets.symmetric(vertical: 16),
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueRow(text.total, formatMoney(_total), strong: true),
          const SizedBox(height: 6),
          // The money must be answered on purpose, so there is no default.
          if (_payment == null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                text.choosePayment,
                style: theme.titleSmall?.copyWith(color: AppColors.waiting),
              ),
            ),
          ActionButton(
            label: text.deliver,
            onPressed: _payment == null ? null : _save,
          ),
        ],
      ),
      children: [
        AppCard(
          child: Row(
            spacing: 12,
            children: [
              IconTile.name(widget.order.shopName),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.order.shopName, style: theme.titleMedium),
                    Text(widget.order.number, style: theme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
        SectionTitle(text.checkQuantities),
        for (final item in widget.order.items) _item(context, item),
        SectionTitle(text.wasMoneyTaken),
        _choice(
          'full',
          Icons.check_circle_outline,
          text.paidFull,
          text.paidFullHint,
        ),
        _choice(
          'partial',
          Icons.pie_chart_outline,
          text.paidPartial,
          text.paidPartialHint,
        ),
        if (_payment == 'partial')
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
            child: TextFormField(
              controller: _amount,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: moneyField(context),
              decoration: InputDecoration(
                labelText: text.amount,
                prefixText: 'Rs. ',
                helperText: _compareWithBill(text),
                helperMaxLines: 3,
                helperStyle: _hintStyle,
              ),
            ),
          ),
        _choice('none', Icons.schedule, text.paidNone, text.paidNoneHint),
      ],
    );
  }

  /// How the typed amount differs from the bill: 1,000 can become 10,000.
  String? _compareWithBill(AppText text) {
    final taken = parseTypedMoney(_amount.text);
    if (taken == null || taken == _total) return null;
    return taken > _total
        ? text.moreThanBill(formatMoney(taken - _total))
        : text.staysOnCredit(formatMoney(_total - taken));
  }

  bool get _tooMuch =>
      _payment == 'partial' && (parseTypedMoney(_amount.text) ?? 0) > _total;

  TextStyle? get _hintStyle => _tooMuch
      ? Theme.of(context).textTheme.titleSmall?.copyWith(color: AppColors.error)
      : null;

  Widget _choice(String value, IconData icon, String title, String hint) {
    final theme = Theme.of(context).textTheme;
    final selected = _payment == value;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      child: AppCard(
        selected: selected,
        onTap: () => setState(() => _payment = value),
        child: Row(
          spacing: 12,
          children: [
            Icon(icon, color: selected ? AppColors.brand : AppColors.muted),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.titleMedium),
                  Text(hint, style: theme.bodySmall),
                ],
              ),
            ),
            Icon(
              selected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              color: selected ? AppColors.brand : AppColors.muted,
            ),
          ],
        ),
      ),
    );
  }

  Widget _item(BuildContext context, OrderItem item) {
    final text = context.text;
    final theme = Theme.of(context).textTheme;
    final given = _given[item.id]!;
    final rest = item.ordered - given;
    void set(int value) => setState(() => _given[item.id] = value);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(item.name, style: theme.titleMedium),
          Text(
            [
              if (item.sizeText.isNotEmpty) item.sizeText,
              formatMoney(item.unitPrice),
            ].join('  •  '),
            style: theme.bodySmall,
          ),
          const SizedBox(height: 8),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: Text(
                  text.orderedAndGiven('${item.ordered}', '$given'),
                  style: theme.titleSmall?.copyWith(
                    color: rest > 0 ? AppColors.waiting : AppColors.good,
                  ),
                ),
              ),
              QuantityStepper(
                value: given,
                onLess: given > 0 ? () => set(given - 1) : null,
                onMore: rest > 0 ? () => set(given + 1) : null,
                onTapValue: () async {
                  final typed = await showDialog<int>(
                    context: context,
                    builder: (_) =>
                        QuantityDialog(qty: given, most: item.ordered),
                  );
                  if (typed != null && mounted) set(typed);
                },
              ),
            ],
          ),
          if (rest > 0)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _restInStock.contains(item.id),
              onChanged: (checked) => setState(
                () => checked!
                    ? _restInStock.add(item.id)
                    : _restInStock.remove(item.id),
              ),
              title: Text(text.restInStock('$rest')),
            ),
        ],
      ),
    );
  }
}
