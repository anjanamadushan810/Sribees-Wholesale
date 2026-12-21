import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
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
      SearchField(onSearch: (value) => setState(() => _search = value)),
      Expanded(
        child: PagedList(
          path: '/products',
          query: {'search': _search, 'include_inactive': true},
          parse: Product.fromJson,
          emptyText: context.text.noProducts,
          itemBuilder: (context, product) => ListTile(
            leading: ProductPhoto(path: product.photoUrl, size: 56),
            title: Text('${product.name} ${product.sizeText}'),
            subtitle: Text(
              [
                '${formatMoney(product.shopPrice)}  •  '
                    '${context.text.sellAt(formatMoney(product.mrp))}',
                if (!product.isActive) context.text.hidden,
              ].join('\n'),
            ),
            trailing: Text(
              '${product.stock}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            onTap: () => context.open<void>(ProductForm(product: product)),
          ),
        ),
      ),
    ],
  );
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
  late final _name = TextEditingController(text: _product?.name);
  late final _size = TextEditingController(
    text: _product == null
        ? null
        : moneyForApi(parseMoney(_product!.sizeValue))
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
  XFile? _photo;

  @override
  void dispose() {
    for (final input in [_name, _size, _shopPrice, _mrp, _stock]) {
      input.dispose();
    }
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    final photo = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
    if (photo != null && mounted) setState(() => _photo = photo);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final api = ref.read(apiProvider);
    final values = {
      'name': _name.text.trim(),
      'size_value': moneyForApi(parseTypedMoney(_size.text)!),
      'size_unit': _unit,
      'shop_price': moneyForApi(parseTypedMoney(_shopPrice.text)!),
      'mrp': moneyForApi(parseTypedMoney(_mrp.text)!),
    };
    final existing = _product;
    final saved = Product.fromJson(
      existing == null
          ? await api.post('/products', {
              ...values,
              'stock_qty': int.parse(_stock.text.trim()),
            })
          : await api.patch('/products/${existing.id}', {
              ...values,
              'is_active': _isActive,
            }),
    );
    ref.read(dataVersionProvider.notifier).changed();
    if (mounted) setState(() => _product = saved);
    final photo = _photo;
    if (photo != null) {
      await api.put(
        '/products/${saved.id}/photo',
        FormData.fromMap({
          'file': MultipartFile.fromBytes(
            await photo.readAsBytes(),
            filename: 'photo.jpg',
          ),
        }),
      );
      ref.read(dataVersionProvider.notifier).changed();
    }
    if (!mounted) return;
    context.showMessage(context.text.saved);
    Navigator.pop(context);
  }

  Future<void> _changeStock() async {
    final change = await showDialog<int>(
      context: context,
      builder: (_) => const _StockDialog(),
    );
    if (change == null) return;
    final json = await ref.read(apiProvider).post(
      '/products/${_product!.id}/stock',
      {'change': change},
    );
    ref.read(dataVersionProvider.notifier).changed();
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
    return Scaffold(
      appBar: AppBar(
        title: Text(product == null ? text.newProduct : text.editProduct),
      ),
      body: Form(
        key: _form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              Row(
                spacing: 12,
                children: [
                  if (_photo == null)
                    ProductPhoto(path: product?.photoUrl, size: 96)
                  else
                    const SizedBox.square(
                      dimension: 96,
                      child: Icon(Icons.check_circle, size: 48),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _pick(ImageSource.camera),
                          icon: const Icon(Icons.photo_camera_outlined),
                          label: Text(text.camera),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _pick(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library_outlined),
                          label: Text(text.gallery),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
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
              TextFormField(
                controller: _shopPrice,
                keyboardType: decimal,
                validator: moneyField(context),
                decoration: InputDecoration(labelText: text.shopPrice),
              ),
              TextFormField(
                controller: _mrp,
                keyboardType: decimal,
                validator: moneyField(context),
                decoration: InputDecoration(labelText: text.mrp),
              ),
              if (product == null)
                TextFormField(
                  controller: _stock,
                  keyboardType: TextInputType.number,
                  validator: _wholeNumber,
                  decoration: InputDecoration(labelText: text.stock),
                )
              else ...[
                ValueRow(text.stock, '${product.stock}', strong: true),
                ActionButton(
                  label: text.changeStock,
                  secondary: true,
                  onPressed: _changeStock,
                ),
                SwitchListTile(
                  value: _isActive,
                  onChanged: (value) => setState(() => _isActive = value),
                  title: Text(text.showInApp),
                ),
              ],
              ActionButton(label: text.save, onPressed: _save),
            ],
          ),
        ),
      ),
    );
  }
}

/// Returns a positive number for new goods and a negative one for lost goods.
class _StockDialog extends StatefulWidget {
  const _StockDialog();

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
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.text.changeStock),
    content: TextField(
      controller: _input,
      autofocus: true,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: context.text.quantity,
        errorText: _error,
      ),
    ),
    actions: [
      OutlinedButton(
        onPressed: () => _done(-1),
        child: Text(context.text.removeStock),
      ),
      FilledButton(
        onPressed: () => _done(1),
        child: Text(context.text.addStock),
      ),
    ],
  );
}
