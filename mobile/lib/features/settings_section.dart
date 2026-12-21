import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/session.dart';
import '../core/widgets.dart';
import 'login_screen.dart';

/// Language, password and logout: the same for the admin and the shops.
class SettingsSection extends ConsumerWidget {
  const SettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = context.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Row(
                spacing: 12,
                children: [
                  const IconTile(Icons.language),
                  Expanded(
                    child: Text(
                      text.language,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const LanguagePicker(),
            ],
          ),
        ),
        _row(
          context,
          icon: Icons.lock_outline,
          title: text.changePassword,
          onTap: () => context.open<void>(const ChangePasswordScreen()),
        ),
        _row(
          context,
          icon: Icons.logout,
          title: text.logout,
          onTap: () async {
            if (await confirm(context, text.logoutConfirm)) {
              await ref.read(sessionProvider.notifier).logout();
            }
          },
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context, {
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) => AppCard(
    onTap: onTap,
    child: Row(
      spacing: 12,
      children: [
        IconTile(icon),
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        const Icon(Icons.chevron_right, color: AppColors.muted),
      ],
    ),
  );
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(titleSpacing: 4, title: Text(context.text.settings)),
    body: const SingleChildScrollView(
      padding: EdgeInsets.symmetric(vertical: 16),
      child: SettingsSection(),
    ),
  );
}

class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() =>
      _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await ref
        .read(sessionProvider.notifier)
        .changePassword(_current.text, _next.text);
    if (!mounted) return;
    context.showMessage(context.text.passwordChanged);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    return FormPage(
      title: text.changePassword,
      formKey: _form,
      bottom: ActionButton(label: text.save, onPressed: _save),
      children: [
        PasswordField(controller: _current, label: text.currentPassword),
        const SizedBox(height: 16),
        PasswordField(controller: _next, label: text.newPassword),
        const SizedBox(height: 16),
        PasswordField(
          controller: _again,
          label: text.newPasswordAgain,
          validator: (value) =>
              value == _next.text ? null : text.passwordsDiffer,
        ),
      ],
    );
  }
}
