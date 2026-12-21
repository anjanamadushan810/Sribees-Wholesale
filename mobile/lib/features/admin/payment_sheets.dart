import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/widgets.dart';

Future<void> _show(BuildContext context, Widget sheet) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: SingleChildScrollView(child: sheet),
      ),
    );

/// Pay all that is left of one bill.
Future<void> showSettleSheet(BuildContext context, Bill bill) =>
    _show(context, _PaymentSheet(shopName: bill.shopName, bill: bill));

/// Money for the whole account.
Future<void> showReceiveSheet(BuildContext context, Shop shop) =>
    _show(context, _PaymentSheet(shopName: shop.shopName, shop: shop));

Future<void> showVoidSheet(BuildContext context, AccountEntry payment) =>
    _show(context, _VoidSheet(payment: payment));

class _PaymentSheet extends ConsumerStatefulWidget {
  const _PaymentSheet({required this.shopName, this.shop, this.bill});

  final String shopName;
  final Shop? shop;
  final Bill? bill;

  @override
  ConsumerState<_PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends ConsumerState<_PaymentSheet> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  DateTime? _paidAt;

  /// What was sent last, and its id: a retry of the same payment counts once.
  Json? _sent;
  String _requestId = '';

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _paidAt ?? now,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_paidAt ?? now),
    );
    if (time == null) return;
    setState(
      () => _paidAt = DateTime(
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final text = context.text;
    final bill = widget.bill;
    final cents = bill?.due ?? parseTypedMoney(_amount.text)!;
    final amount = formatMoney(cents);
    final question = bill == null
        ? text.receiveConfirm(widget.shopName, amount)
        : text.settleConfirm(amount);
    if (!await confirm(context, question)) return;

    final payment = {
      'amount': moneyForApi(cents),
      'note': _note.text.trim(),
      'paid_at': ?_paidAt?.toUtc().toIso8601String(),
    };
    if (_sent.toString() != payment.toString()) {
      _sent = payment;
      _requestId = const Uuid().v4();
    }
    await ref.read(apiProvider).post(
      bill == null
          ? '/shops/${widget.shop!.id}/payments'
          : '/bills/${bill.id}/settle',
      {...payment, 'client_request_id': _requestId},
    );
    ref.read(dataVersionProvider.notifier).changed();
    if (!mounted) return;
    context.showMessage(text.paymentSaved);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final bill = widget.bill;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(
            bill == null ? text.receiveMoney : text.settle,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(widget.shopName, style: Theme.of(context).textTheme.titleMedium),
          if (bill == null) ...[
            TextFormField(
              controller: _amount,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: moneyField(context),
              decoration: InputDecoration(
                labelText: text.amount,
                helperText: text.receiveHint,
                prefixText: 'Rs. ',
              ),
            ),
            if (widget.shop!.balance > 0)
              OutlinedButton(
                onPressed: () =>
                    _amount.text = moneyForApi(widget.shop!.balance),
                child: Text(
                  text.fullDebt(formatMoney(widget.shop!.balance)),
                  textAlign: TextAlign.center,
                ),
              ),
          ] else
            ValueRow(text.due, formatMoney(bill.due), strong: true),
          TextField(
            controller: _note,
            maxLength: 500,
            decoration: InputDecoration(
              labelText: text.noteOptional,
              counterText: '',
            ),
          ),
          AppCard(
            margin: EdgeInsets.zero,
            onTap: _pickDate,
            child: Row(
              spacing: 12,
              children: [
                const Icon(Icons.event, color: AppColors.brand),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        text.paidOn,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Text(
                        formatDate(_paidAt ?? DateTime.now()),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.edit_outlined, color: AppColors.muted),
              ],
            ),
          ),
          ActionButton(label: text.save, onPressed: _save),
        ],
      ),
    );
  }
}

class _VoidSheet extends ConsumerStatefulWidget {
  const _VoidSheet({required this.payment});

  final AccountEntry payment;

  @override
  ConsumerState<_VoidSheet> createState() => _VoidSheetState();
}

class _VoidSheetState extends ConsumerState<_VoidSheet> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await ref.read(apiProvider).post('/payments/${widget.payment.id}/void', {
      'reason': _reason.text.trim(),
    });
    ref.read(dataVersionProvider.notifier).changed();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(text.voidPayment, style: Theme.of(context).textTheme.titleLarge),
          ValueRow(
            formatDate(widget.payment.at),
            formatMoney(widget.payment.amount),
            longLabel: true,
          ),
          TextFormField(
            controller: _reason,
            maxLength: 200,
            validator: requiredField(context),
            decoration: InputDecoration(
              labelText: text.voidReason,
              counterText: '',
            ),
          ),
          ActionButton(label: text.voidPayment, onPressed: _save),
        ],
      ),
    );
  }
}
