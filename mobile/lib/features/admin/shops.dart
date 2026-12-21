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
import 'summary.dart';

class AdminShops extends ConsumerStatefulWidget {
  const AdminShops({super.key});

  @override
  ConsumerState<AdminShops> createState() => _AdminShopsState();
}

class _AdminShopsState extends ConsumerState<AdminShops> {
  String _search = '';

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SearchField(
        hint: context.text.searchShops,
        onSearch: (value) => setState(() => _search = value),
      ),
      Expanded(
        child: PagedList(
          path: '/shops',
          query: {'search': _search},
          parse: Shop.fromJson,
          emptyText: context.text.noShops,
          emptyIcon: Icons.storefront_outlined,
          header: _search.isEmpty ? (_, _) => const AllDebtCard() : null,
          onRefresh: () => ref.invalidate(adminSummaryProvider),
          itemBuilder: (context, shop) => _ShopCard(shop: shop),
        ),
      ),
    ],
  );
}

class _ShopCard extends StatelessWidget {
  const _ShopCard({required this.shop});

  final Shop shop;

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final theme = Theme.of(context).textTheme;
    final balance = shop.balance;
    return AppCard(
      onTap: () => context.open<void>(ShopScreen(shopId: shop.id)),
      child: Row(
        spacing: 12,
        children: [
          IconTile.name(shop.shopName),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(shop.shopName, style: theme.titleMedium),
                    if (shop.ownerName.isNotEmpty)
                      Text(shop.ownerName, style: theme.bodySmall),
                    if (!shop.isActive) ...[
                      const SizedBox(height: 4),
                      Pill(text.disabled),
                    ],
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      balance > 0
                          ? text.owes
                          : balance == 0
                          ? text.noDebt
                          : text.paidAhead,
                      style: theme.labelMedium?.copyWith(
                        color: balance > 0 ? AppColors.waiting : AppColors.good,
                      ),
                    ),
                    if (balance != 0)
                      Text(
                        formatMoney(balance.abs()),
                        style: theme.titleMedium,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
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
        appBar: AppBar(titleSpacing: 4, title: Text(text.shopDetails)),
        body: Column(
          children: [
            AppTabBar(labels: [text.account, text.bills, text.orders]),
            Expanded(
              child: Loaded(
                scrolls: false,
                load: () async =>
                    Shop.fromJson(await api.get('/shops/$shopId')),
                builder: (context, shop) => TabBarView(
                  children: [
                    AccountList(
                      path: '/shops/$shopId/account',
                      onPaymentTap: (payment) =>
                          showVoidSheet(context, payment),
                      above: _ShopName(shop: shop),
                      below: _ShopInfo(shop: shop),
                      balanceAction: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: AppColors.ink,
                        ),
                        onPressed: () => showReceiveSheet(context, shop),
                        child: Text(text.receiveMoney),
                      ),
                    ),
                    BillList(shopId: shopId),
                    OrderList(shopId: shopId),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShopName extends StatelessWidget {
  const _ShopName({required this.shop});

  final Shop shop;

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 4, 10),
      child: Row(
        spacing: 12,
        children: [
          IconTile.name(shop.shopName),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(shop.shopName, style: theme.titleLarge),
                if (shop.ownerName.isNotEmpty)
                  Text(shop.ownerName, style: theme.bodySmall),
              ],
            ),
          ),
          if (!shop.isActive) Pill(text.disabled),
          PopupMenuButton<Widget>(
            tooltip: text.manage,
            icon: const Icon(Icons.more_vert),
            onSelected: (screen) => context.open<void>(screen),
            itemBuilder: (_) => [
              for (final (icon, label, screen) in [
                (Icons.edit_outlined, text.editShop, ShopForm(shop: shop)),
                (
                  Icons.lock_reset,
                  text.resetPassword,
                  ResetPasswordScreen(shop: shop),
                ),
              ])
                PopupMenuItem(
                  value: screen,
                  height: 56,
                  child: Row(
                    spacing: 12,
                    children: [
                      Icon(icon, color: AppColors.muted),
                      Flexible(child: Text(label, style: theme.bodyLarge)),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ShopInfo extends StatelessWidget {
  const _ShopInfo({required this.shop});

  final Shop shop;

  @override
  Widget build(BuildContext context) => AppCard(
    child: Align(
      alignment: Alignment.centerLeft,
      child: Wrap(
        spacing: 18,
        runSpacing: 6,
        children: [
          if (shop.phone.isNotEmpty)
            _detail(context, Icons.phone_outlined, shop.phone),
          if (shop.address.isNotEmpty)
            _detail(context, Icons.place_outlined, shop.address),
          _detail(context, Icons.person_outline, shop.username),
        ],
      ),
    ),
  );

  Widget _detail(BuildContext context, IconData icon, String value) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 6,
    children: [
      Icon(icon, size: 18, color: AppColors.muted),
      Flexible(child: Text(value)),
    ],
  );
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
    return FormPage(
      title: isNew ? text.newShop : text.editShop,
      formKey: _form,
      bottom: ActionButton(label: text.save, onPressed: _save),
      children: [
        FormSection(
          title: text.shopDetails,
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
          ],
        ),
        if (isNew) ...[
          FormSection(
            title: text.loginDetails,
            children: [
              TextFormField(
                controller: _username,
                autocorrect: false,
                validator: requiredField(context),
                decoration: InputDecoration(
                  labelText: text.username,
                  prefixIcon: const Icon(Icons.person_outline),
                ),
              ),
              PasswordField(controller: _password, label: text.password),
            ],
          ),
          FormSection(
            title: text.oldDebt,
            children: [
              TextFormField(
                controller: _openingBalance,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: moneyField(context, optional: true),
                decoration: InputDecoration(
                  labelText: text.openingBalance,
                  prefixText: 'Rs. ',
                ),
              ),
            ],
          ),
        ] else
          AppCard(
            margin: EdgeInsets.zero,
            padding: EdgeInsets.zero,
            child: SwitchListTile(
              value: _isActive,
              onChanged: (value) => setState(() => _isActive = value),
              title: Text(text.accountActive),
            ),
          ),
      ],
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
    return FormPage(
      title: text.resetPassword,
      formKey: _form,
      bottom: ActionButton(label: text.save, onPressed: _save),
      children: [
        Text(
          widget.shop.shopName,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        Text('${text.username}: ${widget.shop.username}'),
        const SizedBox(height: 16),
        PasswordField(controller: _password, label: text.newPassword),
      ],
    );
  }
}
