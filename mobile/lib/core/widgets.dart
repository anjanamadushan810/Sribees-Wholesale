import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import 'api.dart';
import 'format.dart';
import 'models.dart';
import 'theme.dart';
import 'ui.dart';

export 'theme.dart';
export 'ui.dart';

extension AppTextContext on BuildContext {
  AppText get text => AppText.of(this);

  void showMessage(String message) {
    ScaffoldMessenger.of(this)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), showCloseIcon: true));
  }

  /// "Today 2:06 PM" in lists. Pages of one order or bill show the full date.
  String when(DateTime time) {
    final now = DateTime.now();
    final full = formatDate(time);
    final (day, clock) = (full.substring(0, 10), full.substring(11));
    if (formatDate(now).startsWith(day)) return '${text.today} $clock';
    final yesterday = now.subtract(const Duration(days: 1));
    if (formatDate(yesterday).startsWith(day)) {
      return '${text.yesterday} $clock';
    }
    return full;
  }

  Future<T?> open<T>(Widget screen) =>
      Navigator.of(this).push<T>(MaterialPageRoute(builder: (_) => screen));
}

String errorText(AppText text, Object error) => switch (error) {
  ApiException(:final code) => switch (code) {
    ApiException.noConnection => text.errorConnection,
    'wrong_login' => text.errorWrongLogin,
    'too_many_attempts' => text.errorTooManyAttempts,
    'account_disabled' => text.errorAccountDisabled,
    'login_required' => text.errorLoginRequired,
    'wrong_password' => text.errorWrongPassword,
    'bad_password' => text.errorBadPassword,
    'bad_username' => text.errorBadUsername,
    'username_taken' => text.errorUsernameTaken,
    'order_closed' => text.errorOrderClosed,
    'cart_problems' => text.cartNeedsChanges,
    'nothing_delivered' => text.errorNothingDelivered,
    'not_enough_stock' => text.errorNotEnoughStock,
    'bill_already_paid' => text.errorBillAlreadyPaid,
    'amount_changed' => text.errorAmountChanged,
    'date_in_future' => text.errorDateInFuture,
    'already_voided' => text.errorAlreadyVoided,
    'bad_photo' => text.errorBadPhoto,
    'photo_too_large' => text.errorPhotoTooLarge,
    _ => text.errorUnknown,
  },
  _ => text.errorUnknown,
};

/// [danger] is for work that throws something away or looks like a mistake.
/// [details] are the numbers to check before saying yes.
Future<bool> confirm(
  BuildContext context,
  String question, {
  bool danger = false,
  List<Widget> details = const [],
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => Dialog(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(
              danger ? Icons.warning_amber_rounded : Icons.help_outline,
              size: 44,
              color: danger ? AppColors.waiting : AppColors.brand,
            ),
            const SizedBox(height: 14),
            Text(
              question,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (details.isNotEmpty) const SizedBox(height: 14),
            ...details,
            const SizedBox(height: 22),
            Row(
              spacing: 12,
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(context.text.cancel),
                  ),
                ),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(context.text.yes),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  return answer ?? false;
}

/// Says clearly that something big has worked.
Future<void> showDone(BuildContext context, String title, String amount) =>
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.check_circle, size: 72, color: AppColors.good),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              FitText(
                amount,
                alignment: Alignment.center,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(color: AppColors.muted),
              ),
              const SizedBox(height: 22),
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: Text(context.text.ok),
              ),
            ],
          ),
        ),
      ),
    );

/// A button that waits for its work, cannot be pressed twice and shows errors
/// just above itself, where they are seen even inside a bottom sheet.
class ActionButton extends StatefulWidget {
  const ActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.secondary = false,
  });

  final String label;
  final Future<void> Function()? onPressed;
  final IconData? icon;
  final bool secondary;

  @override
  State<ActionButton> createState() => ActionButtonState();
}

class ActionButtonState extends State<ActionButton> {
  bool _busy = false;
  Object? _error;

  /// Also for the "done" key of the keyboard.
  Future<void> run() async {
    if (_busy || widget.onPressed == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onPressed!();
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = _busy || widget.onPressed == null ? null : run;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 10,
      children: [
        if (_busy)
          const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else if (widget.icon != null)
          Icon(widget.icon, size: 22),
        Flexible(child: Text(widget.label, textAlign: TextAlign.center)),
      ],
    );
    final button = widget.secondary
        ? OutlinedButton(onPressed: onPressed, child: content)
        : FilledButton(onPressed: onPressed, child: content);
    final error = _error;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null) ErrorNote(errorText(context.text, error)),
        button,
      ],
    );
  }
}

class ErrorNote extends StatelessWidget {
  const ErrorNote(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.errorSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        spacing: 10,
        children: [
          const Icon(Icons.error_outline, color: AppColors.error),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(color: AppColors.error),
            ),
          ),
        ],
      ),
    ),
  );
}

class ErrorPanel extends StatelessWidget {
  const ErrorPanel({super.key, required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      child: EmptyState(
        icon: Icons.cloud_off_outlined,
        title: errorText(context.text, error),
        action: FilledButton(
          onPressed: onRetry,
          child: Text(context.text.retry),
        ),
      ),
    ),
  );
}

/// Loads one thing, and loads it again after every change in the app.
class Loaded<T> extends ConsumerStatefulWidget {
  const Loaded({
    super.key,
    required this.load,
    required this.builder,
    this.scrolls = true,
  });

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T value) builder;

  /// False when this is a part of a list that already refreshes.
  final bool scrolls;

  @override
  ConsumerState<Loaded<T>> createState() => _LoadedState<T>();
}

class _LoadedState<T> extends ConsumerState<Loaded<T>> {
  late Future<T> _future = widget.load();

  Future<void> _reload() async {
    setState(() {
      _future = widget.load();
    });
    try {
      await _future;
    } on ApiException {
      // The FutureBuilder shows it.
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(dataVersionProvider, (_, _) => _reload());
    return FutureBuilder(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return ErrorPanel(error: snapshot.error!, onRetry: _reload);
        }
        if (!snapshot.hasData) return const ListSkeleton();
        final child = widget.builder(context, snapshot.data as T);
        return widget.scrolls
            ? RefreshIndicator(onRefresh: _reload, child: child)
            : child;
      },
    );
  }
}

/// An endless list of the pages of one API address.
class PagedList<T> extends ConsumerStatefulWidget {
  PagedList({
    required this.path,
    required this.parse,
    required this.itemBuilder,
    required this.emptyText,
    required this.emptyIcon,
    this.query = const {},
    this.header,
    this.onRefresh,
  }) : super(key: ValueKey('$path $query'));

  final String path;
  final Map<String, Object?> query;
  final T Function(Json) parse;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final String emptyText;
  final IconData emptyIcon;

  /// Built from the whole answer of the first page.
  final Widget Function(BuildContext context, Json page)? header;

  /// Called when the person pulls the list down.
  final VoidCallback? onRefresh;

  @override
  ConsumerState<PagedList<T>> createState() => _PagedListState<T>();
}

class _PagedListState<T> extends ConsumerState<PagedList<T>> {
  static const _pageSize = 50;

  List<T> _items = [];
  Json? _firstPage;
  int _total = 0;
  Object? _error;
  bool _loading = false;

  /// Answers of an older load are ignored after a refresh.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load(fresh: true);
  }

  Future<void> _load({bool fresh = false}) async {
    if (_loading && !fresh) return;
    final generation = fresh ? ++_generation : _generation;
    _loading = true;
    _error = null;
    try {
      final page = await ref.read(apiProvider).get(widget.path, {
        ...widget.query,
        'limit': _pageSize,
        'offset': fresh ? 0 : _items.length,
      });
      if (!mounted || generation != _generation) return;
      setState(() {
        final items = [
          for (final item in page['items'] as List) widget.parse(item as Json),
        ];
        _items = fresh ? items : [..._items, ...items];
        // An empty page ends the list even if the count has changed meanwhile.
        _total = items.isEmpty ? _items.length : page['total'] as int;
        if (fresh) _firstPage = page;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error;
        _loading = false;
      });
      if (fresh && _firstPage != null) {
        context.showMessage(errorText(context.text, error));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(dataVersionProvider, (_, _) => _load(fresh: true));
    final firstPage = _firstPage;
    if (firstPage == null) {
      return _error == null
          ? const ListSkeleton()
          : ErrorPanel(
              error: _error!,
              onRetry: () => setState(() {
                _load(fresh: true);
              }),
            );
    }
    final headers = [?widget.header?.call(context, firstPage)];
    return RefreshIndicator(
      onRefresh: () {
        widget.onRefresh?.call();
        return _load(fresh: true);
      },
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 12, bottom: 96),
        itemCount: headers.length + _items.length + 1,
        itemBuilder: (context, index) {
          if (index < headers.length) return headers[index];
          final position = index - headers.length;
          if (position < _items.length) {
            return widget.itemBuilder(context, _items[position]);
          }
          return _end(context);
        },
      ),
    );
  }

  Widget _end(BuildContext context) {
    if (_items.isEmpty) {
      return EmptyState(icon: widget.emptyIcon, title: widget.emptyText);
    }
    if (_items.length >= _total) return const SizedBox.shrink();
    if (_error != null) {
      return ErrorPanel(
        error: _error!,
        onRetry: () => setState(() {
          _load();
        }),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
    return const Padding(
      padding: EdgeInsets.all(24),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}

/// Reports the text when typing pauses.
class SearchField extends StatefulWidget {
  const SearchField({super.key, required this.onSearch, required this.hint});

  final ValueChanged<String> onSearch;
  final String hint;

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  final _input = TextEditingController();
  int _typed = 0;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _onChanged(String value) async {
    final typed = ++_typed;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (mounted && typed == _typed) widget.onSearch(value.trim());
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.white,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: TextField(
        controller: _input,
        onChanged: _onChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: widget.hint,
          fillColor: AppColors.page,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AppColors.line),
          ),
          prefixIcon: const Icon(Icons.search),
          suffixIcon: ValueListenableBuilder(
            valueListenable: _input,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: context.text.clear,
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _input.clear();
                      _typed++;
                      widget.onSearch('');
                    },
                  ),
          ),
        ),
      ),
    ),
  );
}

class ProductPhoto extends StatelessWidget {
  const ProductPhoto({
    super.key,
    required this.path,
    this.name = '',
    this.size = 72,
  });

  final String? path;

  /// Shown as a letter when there is no photo.
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final empty = name.isNotEmpty
        ? LetterBox(name)
        : ColoredBox(
            color: AppColors.neutralSoft,
            child: Center(
              child: Icon(
                Icons.inventory_2_outlined,
                size: size * 0.4,
                color: const Color(0xFFA79DA2),
              ),
            ),
          );
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox.square(
        dimension: size,
        child: path == null
            ? empty
            : path!.startsWith('data:')
            // Only the demo keeps photos as text.
            ? Image.memory(
                base64Decode(path!.split(',').last),
                fit: BoxFit.cover,
                cacheWidth: 300,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => empty,
              )
            : CachedNetworkImage(
                imageUrl: mediaUrl(path!),
                fit: BoxFit.cover,
                placeholder: (_, _) => empty,
                errorWidget: (_, _, _) => empty,
              ),
      ),
    );
  }
}

/// "400 g  70 in stock". The colour warns when little is left.
class SizeAndStock extends StatelessWidget {
  const SizeAndStock({super.key, required this.product});

  final Product product;

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final theme = Theme.of(context).textTheme;
    final (label, color) = product.stock == 0
        ? (text.outOfStock, AppColors.error)
        : (
            text.inStock('${product.stock}'),
            product.isLow ? AppColors.waiting : AppColors.good,
          );
    return Wrap(
      spacing: 10,
      children: [
        Text(product.sizeText, style: theme.bodySmall),
        Text(label, style: theme.labelMedium?.copyWith(color: color)),
      ],
    );
  }
}

/// A label on the left and a value on the right.
class ValueRow extends StatelessWidget {
  const ValueRow(
    this.label,
    this.value, {
    super.key,
    this.strong = false,
    this.longLabel = false,
  });

  final String label, value;
  final bool strong;

  /// Gives the label more of the width than the value.
  final bool longLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        spacing: 16,
        children: [
          Expanded(
            flex: longLabel ? 3 : 2,
            child: Text(
              label,
              style: strong
                  ? theme.titleMedium
                  : theme.bodyLarge?.copyWith(color: AppColors.muted),
            ),
          ),
          Expanded(
            flex: longLabel ? 2 : 3,
            child: FitText(
              value,
              style: strong ? theme.titleLarge : theme.titleMedium,
            ),
          ),
        ],
      ),
    );
  }
}

class StatusLabel extends StatelessWidget {
  const StatusLabel(this.status, {super.key});

  final String status;

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    return switch (status) {
      'pending' => Pill.waiting(text.statusPending),
      'delivered' => Pill.good(text.statusDelivered),
      'cancelled' => Pill(text.statusCancelled),
      'paid' => Pill.good(text.billPaid),
      'partly_paid' => Pill.waiting(text.billPartlyPaid),
      _ => Pill(
        text.billUnpaid,
        color: AppColors.error,
        background: AppColors.errorSoft,
      ),
    };
  }
}

/// The one number that matters on an account page.
class BalancePanel extends StatelessWidget {
  const BalancePanel({super.key, required this.balance, this.action});

  final int balance;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final text = context.text;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: balance > 0 ? AppColors.brand : AppColors.good,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            balance < 0
                ? text.advance
                : balance == 0
                ? text.noDebt
                : text.debt,
            style: theme.titleMedium?.copyWith(color: Colors.white),
          ),
          const SizedBox(height: 4),
          FitText(
            formatMoney(balance.abs()),
            alignment: Alignment.centerLeft,
            style: theme.headlineMedium?.copyWith(
              color: Colors.white,
              fontSize: 34,
            ),
          ),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}

String? Function(String?) requiredField(BuildContext context) =>
    (value) =>
        value == null || value.trim().isEmpty ? context.text.required : null;

String? Function(String?) moneyField(
  BuildContext context, {
  bool optional = false,
}) =>
    (value) =>
        (optional && (value ?? '').trim().isEmpty) ||
            parseTypedMoney(value ?? '') != null
        ? null
        : context.text.errorBadAmount;
