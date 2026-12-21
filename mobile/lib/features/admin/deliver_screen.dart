import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/widgets.dart';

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
    if (!await confirm(context, text.deliverConfirm(formatMoney(_total)))) {
      return;
    }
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
      if (_payment == 'partial')
        'amount': moneyForApi(parseTypedMoney(_amount.text)!),
    });
    ref.read(dataVersionProvider.notifier).changed();
    if (!mounted) return;
    context.showMessage(text.orderDelivered);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    return Scaffold(
      appBar: AppBar(title: Text(text.deliverTitle)),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            ListTile(
              title: Text(widget.order.shopName),
              subtitle: Text(widget.order.number),
            ),
            for (final item in widget.order.items) _item(context, item),
            const Divider(),
            ValueRow(text.total, formatMoney(_total), strong: true),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Text(
                    text.moneyTaken,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  RadioGroup<String>(
                    groupValue: _payment,
                    onChanged: (value) => setState(() => _payment = value),
                    child: Column(
                      children: [
                        RadioListTile(
                          value: 'full',
                          title: Text(text.paidFull),
                        ),
                        RadioListTile(
                          value: 'partial',
                          title: Text(text.paidPartial),
                        ),
                        RadioListTile(
                          value: 'none',
                          title: Text(text.paidNone),
                        ),
                      ],
                    ),
                  ),
                  if (_payment == 'partial')
                    TextFormField(
                      controller: _amount,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: moneyField(context),
                      decoration: InputDecoration(labelText: text.amount),
                    ),
                  // The money must be answered on purpose, so there is no default.
                  ActionButton(
                    label: text.deliver,
                    onPressed: _payment == null ? null : _save,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _item(BuildContext context, OrderItem item) {
    final given = _given[item.id]!;
    final rest = item.ordered - given;
    void set(int value) => setState(() => _given[item.id] = value);
    return Column(
      children: [
        ListTile(
          title: Text('${item.name} ${item.sizeText}'),
          subtitle: Text(
            '${formatMoney(item.unitPrice)}  •  '
            '${context.text.orderedAndGiven('${item.ordered}', '$given')}',
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              IconButton.filledTonal(
                onPressed: given > 0 ? () => set(given - 1) : null,
                icon: const Icon(Icons.remove),
              ),
              Text('$given', style: Theme.of(context).textTheme.titleLarge),
              IconButton.filledTonal(
                onPressed: rest > 0 ? () => set(given + 1) : null,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
        if (rest > 0)
          CheckboxListTile(
            value: _restInStock.contains(item.id),
            onChanged: (checked) => setState(
              () => checked!
                  ? _restInStock.add(item.id)
                  : _restInStock.remove(item.id),
            ),
            title: Text(context.text.restInStock('$rest')),
          ),
      ],
    );
  }
}
