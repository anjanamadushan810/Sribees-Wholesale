import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/widgets.dart';
import '../account_list.dart';
import '../bills.dart';
import '../login_screen.dart';
import '../orders.dart';
import 'payment_sheets.dart';

class AdminShops extends StatefulWidget {
  const AdminShops({super.key});

  @override
  State<AdminShops> createState() => _AdminShopsState();
}

class _AdminShopsState extends State<AdminShops> {
  String _search = '';

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SearchField(onSearch: (value) => setState(() => _search = value)),
      Expanded(
        child: PagedList(
          path: '/shops',
          query: {'search': _search},
          parse: Shop.fromJson,
          emptyText: context.text.noShops,
          itemBuilder: (context, shop) => ListTile(
            title: Text(shop.shopName),
            subtitle: Text(
              [
                if (shop.ownerName.isNotEmpty) shop.ownerName,
                if (!shop.isActive) context.text.disabled,
              ].join('  •  '),
            ),
            trailing: Text(
              formatMoney(shop.balance),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: shop.balance > 0
                    ? Theme.of(context).colorScheme.error
                    : null,
              ),
            ),
            onTap: () => context.open<void>(ShopScreen(shopId: shop.id)),
          ),
        ),
      ),
    ],
  );
}

class ShopScreen extends ConsumerWidget {
  const ShopScreen({super.key, required this.shopId});

  final String shopId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(apiProvider);
    final text = context.text;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(text.shops),
          bottom: TabBar(
            tabs: [
              Tab(text: text.account),
              Tab(text: text.bills),
              Tab(text: text.orders),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            AccountList(
              path: '/shops/$shopId/account',
              onPaymentTap: (payment) => showVoidSheet(context, payment),
              below: Loaded(
                scrolls: false,
                load: () async =>
                    Shop.fromJson(await api.get('/shops/$shopId')),
                builder: (context, shop) => _ShopActions(shop: shop),
              ),
            ),
            BillList(shopId: shopId),
            OrderList(shopId: shopId),
          ],
        ),
      ),
    );
  }
}

class _ShopActions extends StatelessWidget {
  const _ShopActions({required this.shop});

  final Shop shop;

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final details = [shop.ownerName, shop.phone, shop.address, shop.username];
    return Column(
      children: [
        ListTile(
          title: Text(
            shop.shopName,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          subtitle: Text(details.where((line) => line.isNotEmpty).join('\n')),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => showReceiveSheet(context, shop),
                icon: const Icon(Icons.payments_outlined),
                label: Text(text.receiveMoney),
              ),
              OutlinedButton(
                onPressed: () => context.open<void>(ShopForm(shop: shop)),
                child: Text(text.editShop),
              ),
              OutlinedButton(
                onPressed: () =>
                    context.open<void>(ResetPasswordScreen(shop: shop)),
                child: Text(text.resetPassword),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class ShopForm extends ConsumerStatefulWidget {
  const ShopForm({super.key, this.shop});

  /// Null for a new shop.
  final Shop? shop;

  @override
  ConsumerState<ShopForm> createState() => _ShopFormState();
}

class _ShopFormState extends ConsumerState<ShopForm> {
  final _form = GlobalKey<FormState>();
  late final _shopName = TextEditingController(text: widget.shop?.shopName);
  late final _ownerName = TextEditingController(text: widget.shop?.ownerName);
  late final _phone = TextEditingController(text: widget.shop?.phone);
  late final _address = TextEditingController(text: widget.shop?.address);
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _openingBalance = TextEditingController();
  late bool _isActive = widget.shop?.isActive ?? true;

  @override
  void dispose() {
    for (final input in [
      _shopName,
      _ownerName,
      _phone,
      _address,
      _username,
      _password,
      _openingBalance,
    ]) {
      input.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final api = ref.read(apiProvider);
    final shop = widget.shop;
    final details = {
      'shop_name': _shopName.text.trim(),
      'owner_name': _ownerName.text.trim(),
      'phone': _phone.text.trim(),
      'address': _address.text.trim(),
    };
    if (shop == null) {
      final oldDebt = parseTypedMoney(_openingBalance.text);
      await api.post('/shops', {
        ...details,
        'username': _username.text,
        'password': _password.text,
        if (oldDebt != null) 'opening_balance': moneyForApi(oldDebt),
      });
    } else {
      await api.patch('/shops/${shop.id}', {
        ...details,
        'is_active': _isActive,
      });
    }
    ref.read(dataVersionProvider.notifier).changed();
    if (!mounted) return;
    context.showMessage(context.text.saved);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final isNew = widget.shop == null;
    return Scaffold(
      appBar: AppBar(title: Text(isNew ? text.newShop : text.editShop)),
      body: Form(
        key: _form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              TextFormField(
                controller: _shopName,
                validator: requiredField(context),
                decoration: InputDecoration(labelText: text.shopName),
              ),
              TextFormField(
                controller: _ownerName,
                decoration: InputDecoration(labelText: text.ownerName),
              ),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: text.phone),
              ),
              TextFormField(
                controller: _address,
                decoration: InputDecoration(labelText: text.address),
              ),
              if (isNew) ...[
                TextFormField(
                  controller: _username,
                  autocorrect: false,
                  validator: requiredField(context),
                  decoration: InputDecoration(labelText: text.username),
                ),
                PasswordField(controller: _password, label: text.password),
                TextFormField(
                  controller: _openingBalance,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  validator: moneyField(context, optional: true),
                  decoration: InputDecoration(labelText: text.openingBalance),
                ),
              ] else
                SwitchListTile(
                  value: _isActive,
                  onChanged: (value) => setState(() => _isActive = value),
                  title: Text(text.accountActive),
                ),
              ActionButton(label: text.save, onPressed: _save),
            ],
          ),
        ),
      ),
    );
  }
}

class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key, required this.shop});

  final Shop shop;

  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await ref.read(apiProvider).post(
      '/shops/${widget.shop.id}/reset-password',
      {'password': _password.text},
    );
    if (!mounted) return;
    context.showMessage(context.text.passwordChanged);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    return Scaffold(
      appBar: AppBar(title: Text(text.resetPassword)),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('${widget.shop.shopName} (${widget.shop.username})'),
            const SizedBox(height: 16),
            PasswordField(controller: _password, label: text.newPassword),
            const SizedBox(height: 16),
            ActionButton(label: text.save, onPressed: _save),
          ],
        ),
      ),
    );
  }
}
