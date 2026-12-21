import 'package:flutter/material.dart';

import '../core/widgets.dart';

/// Types a quantity from 0 to [most].
class QuantityDialog extends StatefulWidget {
  const QuantityDialog({super.key, required this.qty, required this.most});

  final int qty, most;

  @override
  State<QuantityDialog> createState() => _QuantityDialogState();
}

class _QuantityDialogState extends State<QuantityDialog> {
  late final _input = TextEditingController(text: '${widget.qty}');
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _done() {
    final value = int.tryParse(_input.text.trim());
    if (value == null || value < 0) {
      setState(() => _error = context.text.errorBadNumber);
    } else if (value > widget.most) {
      setState(() => _error = context.text.atMost('${widget.most}'));
    } else {
      Navigator.pop(context, value);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.text.quantity),
    content: TextField(
      controller: _input,
      autofocus: true,
      keyboardType: TextInputType.number,
      onSubmitted: (_) => _done(),
      decoration: InputDecoration(errorText: _error),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.text.cancel),
      ),
      FilledButton(onPressed: _done, child: Text(context.text.ok)),
    ],
  );
}
