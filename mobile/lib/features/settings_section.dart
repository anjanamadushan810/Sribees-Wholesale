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
      children: [
        ListTile(
          leading: const Icon(Icons.language),
          title: Text(text.language),
          trailing: const LanguagePicker(),
        ),
        ListTile(
          leading: const Icon(Icons.lock_outline),
          title: Text(text.changePassword),
          onTap: () => context.open<void>(const ChangePasswordScreen()),
        ),
        ListTile(
          leading: const Icon(Icons.logout),
          title: Text(text.logout),
          onTap: () async {
            if (await confirm(context, text.logoutConfirm)) {
              await ref.read(sessionProvider.notifier).logout();
            }
          },
        ),
      ],
    );
  }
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
    return Scaffold(
      appBar: AppBar(title: Text(text.changePassword)),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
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
            const SizedBox(height: 24),
            ActionButton(label: text.save, onPressed: _save),
          ],
        ),
      ),
    );
  }
}
