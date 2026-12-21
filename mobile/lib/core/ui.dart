import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// The white box that holds one thing: a product, an order, a group of rows.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(14),
    this.margin = const EdgeInsets.fromLTRB(16, 0, 16, 10),
    this.selected = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding, margin;
  final bool selected;

  @override
  Widget build(BuildContext context) => Padding(
    padding: margin,
    child: Material(
      color: selected ? AppColors.brandSoft : Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? AppColors.brand : AppColors.line,
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
    ),
  );
}

/// A small coloured label.
class Pill extends StatelessWidget {
  const Pill(
    this.label, {
    super.key,
    this.color = AppColors.muted,
    this.background = AppColors.neutralSoft,
  });

  const Pill.good(this.label, {super.key})
    : color = AppColors.good,
      background = AppColors.goodSoft;

  const Pill.waiting(this.label, {super.key})
    : color = AppColors.waiting,
      background = AppColors.waitingSoft;

  final String label;
  final Color color, background;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color),
      ),
    ),
  );
}

/// Quiet colours that help to tell shops, and products without a photo, apart.
const _tints = [
  (Color(0xFFE3EEFB), Color(0xFF23558C)),
  (Color(0xFFE4F4EA), Color(0xFF1B6A3C)),
  (Color(0xFFFFF0DC), Color(0xFF8A4400)),
  (Color(0xFFEEE8FA), Color(0xFF5B3E99)),
  (Color(0xFFDFF3F3), Color(0xFF14605F)),
  (Color(0xFFFBE8EE), Color(0xFF96244C)),
];

/// The first letter of a name, filling whatever box it is given. The same name
/// always gets the same colours.
class LetterBox extends StatelessWidget {
  const LetterBox(this.name, {super.key});

  final String name;

  @override
  Widget build(BuildContext context) {
    final sum = name.codeUnits.fold(0, (sum, unit) => sum + unit);
    final (background, color) = _tints[sum % _tints.length];
    return ExcludeSemantics(
      child: ColoredBox(
        color: background,
        child: Center(
          child: FractionallySizedBox(
            widthFactor: 0.5,
            heightFactor: 0.5,
            child: FittedBox(
              child: Text(
                name.trim().characters.take(1).toString().toUpperCase(),
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(color: color),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An icon, or the first letter of a name, on a soft square.
class IconTile extends StatelessWidget {
  const IconTile(
    this.icon, {
    super.key,
    this.color = AppColors.brand,
    this.background = AppColors.brandSoft,
  }) : name = null;

  const IconTile.name(String this.name, {super.key})
    : icon = null,
      color = AppColors.muted,
      background = AppColors.neutralSoft;

  final IconData? icon;
  final String? name;
  final Color color, background;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 42,
      height: 42,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: name == null
          ? Icon(icon, color: color, size: 24)
          : LetterBox(name!),
    ),
  );
}

/// Grey boxes where a list is about to appear.
class ListSkeleton extends StatefulWidget {
  const ListSkeleton({super.key});

  @override
  State<ListSkeleton> createState() => _ListSkeletonState();
}

class _ListSkeletonState extends State<ListSkeleton>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
    lowerBound: 0.45,
    value: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  static Widget _box(double width, double height) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: AppColors.neutralSoft,
      borderRadius: BorderRadius.circular(8),
    ),
  );

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    physics: const NeverScrollableScrollPhysics(),
    padding: const EdgeInsets.only(top: 12),
    child: FadeTransition(
      opacity: _pulse,
      child: Column(
        children: [
          for (var card = 0; card < 5; card++)
            AppCard(
              child: Row(
                spacing: 12,
                children: [
                  _box(64, 64),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: [_box(150, 14), _box(90, 14)],
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

/// What to show, and what to do, when there is nothing in a list.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.hint,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? hint;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: const BoxDecoration(
              color: AppColors.brandSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 42, color: AppColors.brand),
          ),
          const SizedBox(height: 18),
          Text(title, style: theme.titleLarge, textAlign: TextAlign.center),
          if (hint != null) ...[
            const SizedBox(height: 6),
            Text(
              hint!,
              textAlign: TextAlign.center,
              style: theme.bodyLarge?.copyWith(color: AppColors.muted),
            ),
          ],
          if (action != null) ...[const SizedBox(height: 20), action!],
        ],
      ),
    );
  }
}

/// Holds the main button of a page, always in reach of the thumb. Put it at
/// the end of a Column, so that it moves up with the keyboard.
class BottomBar extends StatelessWidget {
  const BottomBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: AppColors.line)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: child,
      ),
    ),
  );
}

/// A page with inputs that scroll above a button that stays in view.
class FormPage extends StatelessWidget {
  const FormPage({
    super.key,
    required this.title,
    required this.formKey,
    required this.children,
    required this.bottom,
    this.padding = const EdgeInsets.all(16),
  });

  final String title;
  final GlobalKey<FormState> formKey;
  final List<Widget> children;
  final Widget bottom;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(titleSpacing: 4, title: Text(title)),
    body: Form(
      key: formKey,
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: padding,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
          BottomBar(child: bottom),
        ],
      ),
    ),
  );
}

/// A titled white box around the inputs that belong together.
class FormSection extends StatelessWidget {
  const FormSection({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AppCard(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        ...children,
      ],
    ),
  );
}

/// − 2 +. A null callback turns that side off.
class QuantityStepper extends StatelessWidget {
  const QuantityStepper({
    super.key,
    required this.value,
    required this.onLess,
    required this.onMore,
    this.onTapValue,
  });

  final int value;
  final VoidCallback? onLess, onMore, onTapValue;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _button(Icons.remove, onLess),
      InkWell(
        onTap: onTapValue,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          constraints: const BoxConstraints(minWidth: 46, minHeight: 48),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            '$value',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              decoration: onTapValue == null ? null : TextDecoration.underline,
              decorationStyle: TextDecorationStyle.dotted,
              decorationColor: AppColors.muted,
            ),
          ),
        ),
      ),
      _button(Icons.add, onMore),
    ],
  );

  Widget _button(IconData icon, VoidCallback? onPressed) => IconButton(
    onPressed: onPressed == null
        ? null
        : () {
            HapticFeedback.selectionClick();
            onPressed();
          },
    icon: Icon(icon),
    style: IconButton.styleFrom(
      minimumSize: const Size.square(44),
      backgroundColor: AppColors.brandSoft,
      foregroundColor: AppColors.brand,
      disabledBackgroundColor: AppColors.neutralSoft,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
}

/// Tabs whose words shrink a little rather than being cut off.
class AppTabBar extends StatelessWidget {
  const AppTabBar({super.key, required this.labels});

  final List<String> labels;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    child: TabBar(
      tabs: [
        for (final label in labels)
          Tab(
            height: 50,
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
          ),
      ],
    ),
  );
}

/// An amount that shrinks when there is no room, and is never cut off.
class FitText extends StatelessWidget {
  const FitText(
    this.text, {
    super.key,
    this.style,
    this.alignment = Alignment.centerRight,
  });

  final String text;
  final TextStyle? style;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: alignment,
    child: Text(text, style: style, maxLines: 1),
  );
}
