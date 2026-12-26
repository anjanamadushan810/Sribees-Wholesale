import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/widgets.dart';

class AdminProducts extends StatefulWidget {
  const AdminProducts({super.key});

  @override
  State<AdminProducts> createState() => _AdminProductsState();
}

class _AdminProductsState extends State<AdminProducts> {
  String _search = '';

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SearchField(
        hint: context.text.searchProducts,
        onSearch: (value) => setState(() => _search = value),
      ),
      Expanded(
        child: PagedList(
          path: '/products',
          query: {'search': _search, 'include_inactive': true},
          parse: Product.fromJson,
          emptyText: context.text.noProducts,
          emptyIcon: Icons.inventory_2_outlined,
          itemBuilder: (context, product) => _ProductCard(product: product),
        ),
      ),
    ],
  );
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({required this.product});

  final Product product;

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final theme = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.all(12),
      onTap: () => context.open<void>(
        product.isOnline
            ? OnlineProductPage(product: product)
            : ProductForm(product: product),
      ),
      child: Row(
        spacing: 12,
        children: [
          ProductPhoto(path: product.photoUrl, name: product.name),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(product.name, style: theme.titleMedium),
                SizeAndStock(product: product),
                Text(formatMoney(product.shopPrice), style: theme.titleMedium),
                Text(
                  text.sellAt(formatMoney(product.mrp)),
                  style: theme.bodySmall,
                ),
                if (!product.isActive) ...[
                  const SizedBox(height: 6),
                  Pill(text.hidden),
                ],
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.muted),
        ],
      ),
    );
  }
}

/// Goods of Sribees Online: the admin only decides whether shops see them.
class OnlineProductPage extends ConsumerStatefulWidget {
  const OnlineProductPage({super.key, required this.product});

  final Product product;

  @override
  ConsumerState<OnlineProductPage> createState() => _OnlineProductPageState();
}

class _OnlineProductPageState extends ConsumerState<OnlineProductPage> {
  final _form = GlobalKey<FormState>();
  late bool _isActive = widget.product.isActive;

  Future<void> _save() async {
    await ref
        .read(dataVersionProvider.notifier)
        .afterwards(
          ref.read(apiProvider).patch('/products/${widget.product.id}', {
            'is_active': _isActive,
          }),
        );
    if (!mounted) return;
    context.showMessage(context.text.saved);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final product = widget.product;
    final theme = Theme.of(context).textTheme;
    return FormPage(
      title: text.editProduct,
      formKey: _form,
      bottom: ActionButton(label: text.save, onPressed: _save),
      children: [
        FormSection(
          title: text.details,
          children: [
            Row(
              spacing: 14,
              children: [
                ProductPhoto(
                  path: product.photoUrl,
                  name: product.name,
                  size: 108,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(product.name, style: theme.titleMedium),
                      SizeAndStock(product: product),
                    ],
                  ),
                ),
              ],
            ),
            ValueRow(text.shopPrice, formatMoney(product.shopPrice)),
            ValueRow(text.mrp, formatMoney(product.mrp)),
            Text(text.managedOnline, style: theme.bodySmall),
          ],
        ),
        AppCard(
          margin: EdgeInsets.zero,
          padding: EdgeInsets.zero,
          child: SwitchListTile(
            value: _isActive,
            onChanged: (value) => setState(() => _isActive = value),
            title: Text(text.showInApp),
          ),
        ),
      ],
    );
  }
}

class ProductForm extends ConsumerStatefulWidget {
  const ProductForm({super.key, this.product});

  /// Null for a new product.
  final Product? product;

  @override
  ConsumerState<ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends ConsumerState<ProductForm> {
  final _form = GlobalKey<FormState>();

  /// Set after the first save, so a failed photo does not create it again.
  late Product? _product = widget.product;
  final _newProductId = RequestId();
  final _stockChangeId = RequestId();
  late final _name = TextEditingController(text: _product?.name);
  late final _size = TextEditingController(
    text: _product?.sizeValue == null
        ? null
        : moneyForApi(parseMoney(_product!.sizeValue!))
              .replaceFirst(RegExp(r'\.00$'), ''),
  );
  late final _shopPrice = TextEditingController(
    text: _product == null ? null : moneyForApi(_product!.shopPrice),
  );
  late final _mrp = TextEditingController(
    text: _product == null ? null : moneyForApi(_product!.mrp),
  );
  final _stock = TextEditingController(text: '0');
  late String _unit = _product?.sizeUnit ?? 'g';
  late bool _isActive = _product?.isActive ?? true;
  Uint8List? _photo;

  @override
  void dispose() {
    for (final input in [_name, _size, _shopPrice, _mrp, _stock]) {
      input.dispose();
    }
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    try {
      final photo = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      final bytes = await photo?.readAsBytes();
      if (bytes != null && mounted) setState(() => _photo = bytes);
    } on PlatformException {
      // The phone did not allow the camera or the gallery.
      if (mounted) context.showMessage(context.text.errorCamera);
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final api = ref.read(apiProvider);
    final lists = ref.read(dataVersionProvider.notifier);
    final values = {
      'name': _name.text.trim(),
      'size_value': moneyForApi(parseTypedMoney(_size.text)!),
      'size_unit': _unit,
      'shop_price': moneyForApi(parseTypedMoney(_shopPrice.text)!),
      'mrp': moneyForApi(parseTypedMoney(_mrp.text)!),
    };
    final existing = _product;
    final saved = Product.fromJson(
      await lists.afterwards(
        existing == null
            ? api.post(
                '/products',
                _newProductId.addTo({
                  ...values,
                  'stock_qty': int.parse(_stock.text.trim()),
                }),
              )
            : api.patch('/products/${existing.id}', {
                ...values,
                'is_active': _isActive,
              }),
      ),
    );
    if (mounted) setState(() => _product = saved);
    final photo = _photo;
    if (photo != null) {
      await api.put(
        '/products/${saved.id}/photo',
        FormData.fromMap({
          'file': MultipartFile.fromBytes(photo, filename: 'photo.jpg'),
        }),
      );
      lists.changed();
    }
    if (!mounted) return;
    context.showMessage(context.text.saved);
    Navigator.pop(context);
  }

  Future<void> _changeStock() async {
    final change = await showDialog<int>(
      context: context,
      builder: (_) => _StockDialog(stock: _product!.stock),
    );
    if (change == null || !mounted) return;
    final json = await ref
        .read(dataVersionProvider.notifier)
        .afterwards(
          ref
              .read(apiProvider)
              .post(
                '/products/${_product!.id}/stock',
                _stockChangeId.addTo({'change': change}),
              ),
        );
    _stockChangeId.done();
    if (mounted) setState(() => _product = Product.fromJson(json));
  }

  String? _wholeNumber(String? value) {
    final number = int.tryParse((value ?? '').trim());
    return number == null || number < 0 ? context.text.errorBadNumber : null;
  }

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final product = _product;
    const decimal = TextInputType.numberWithOptions(decimal: true);
    return FormPage(
      title: product == null ? text.newProduct : text.editProduct,
      formKey: _form,
      bottom: ActionButton(label: text.save, onPressed: _save),
      children: [
        if (product != null)
          FormSection(
            title: text.stock,
            children: [
              Text(
                '${product.stock}',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              ActionButton(
                label: text.changeStock,
                icon: Icons.swap_vert,
                secondary: true,
                onPressed: _changeStock,
              ),
            ],
          ),
        FormSection(
          title: text.photo,
          children: [
            Row(
              spacing: 14,
              children: [
                if (_photo == null)
                  ProductPhoto(
                    path: product?.photoUrl,
                    name: product?.name ?? '',
                    size: 108,
                  )
                else
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(
                      _photo!,
                      width: 108,
                      height: 108,
                      fit: BoxFit.cover,
                      cacheWidth: 400,
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      _photoButton(
                        Icons.photo_camera_outlined,
                        text.camera,
                        ImageSource.camera,
                      ),
                      _photoButton(
                        Icons.photo_library_outlined,
                        text.gallery,
                        ImageSource.gallery,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
        FormSection(
          title: text.details,
          children: [
            TextFormField(
              controller: _name,
              validator: requiredField(context),
              decoration: InputDecoration(labelText: text.productName),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _size,
                    keyboardType: decimal,
                    validator: moneyField(context),
                    decoration: InputDecoration(labelText: text.size),
                  ),
                ),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _unit,
                    decoration: InputDecoration(labelText: text.unit),
                    items: [
                      for (final unit in const ['g', 'kg', 'ml', 'l'])
                        DropdownMenuItem(value: unit, child: Text(unit)),
                    ],
                    onChanged: (unit) => _unit = unit!,
                  ),
                ),
              ],
            ),
            if (product == null)
              TextFormField(
                controller: _stock,
                keyboardType: TextInputType.number,
                validator: _wholeNumber,
                decoration: InputDecoration(labelText: text.stock),
              ),
          ],
        ),
        FormSection(
          title: text.prices,
          children: [
            TextFormField(
              controller: _shopPrice,
              keyboardType: decimal,
              validator: moneyField(context),
              decoration: InputDecoration(
                labelText: text.shopPrice,
                prefixText: 'Rs. ',
              ),
            ),
            TextFormField(
              controller: _mrp,
              keyboardType: decimal,
              validator: moneyField(context),
              decoration: InputDecoration(
                labelText: text.mrp,
                prefixText: 'Rs. ',
              ),
            ),
          ],
        ),
        if (product != null)
          AppCard(
            margin: EdgeInsets.zero,
            padding: EdgeInsets.zero,
            child: SwitchListTile(
              value: _isActive,
              onChanged: (value) => setState(() => _isActive = value),
              title: Text(text.showInApp),
            ),
          ),
      ],
    );
  }

  Widget _photoButton(IconData icon, String label, ImageSource source) =>
      OutlinedButton(
        onPressed: () => _pick(source),
        child: Row(
          spacing: 10,
          children: [
            Icon(icon, size: 22),
            Flexible(child: FitText(label, alignment: Alignment.centerLeft)),
          ],
        ),
      );
}

/// Returns a positive number for new goods and a negative one for lost goods.
class _StockDialog extends StatefulWidget {
  const _StockDialog({required this.stock});

  final int stock;

  @override
  State<_StockDialog> createState() => _StockDialogState();
}

class _StockDialogState extends State<_StockDialog> {
  final _input = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _done(int sign) {
    final value = int.tryParse(_input.text.trim());
    if (value == null || value <= 0) {
      setState(() => _error = context.text.errorBadNumber);
    } else {
      Navigator.pop(context, sign * value);
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Text(
            context.text.changeStock,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(context.text.inStock('${widget.stock}')),
          TextField(
            controller: _input,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: context.text.quantity,
              errorText: _error,
            ),
          ),
          FilledButton.icon(
            onPressed: () => _done(1),
            icon: const Icon(Icons.add),
            label: Text(context.text.addStock),
          ),
          OutlinedButton.icon(
            onPressed: () => _done(-1),
            icon: const Icon(Icons.remove),
            label: Text(context.text.removeStock),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.text.cancel),
          ),
        ],
      ),
    ),
  );
}
