import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/session.dart';
import '../core/widgets.dart';
import '../demo/demo_data.dart';
import '../demo/demo_server.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_form.currentState!.validate()) return;
    await ref
        .read(sessionProvider.notifier)
        .login(_username.text, _password.text);
  }

  /// The example logins; tapping one fills in the form.
  Widget _demoLogins(DemoServer server) => Card(
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text(context.text.demoTitle, textAlign: TextAlign.center),
        ),
        for (final login in demoLogins)
          ListTile(
            title: Text('${login.role}: ${login.username}'),
            subtitle: Text(login.password),
            trailing: const Icon(Icons.touch_app_outlined),
            onTap: () {
              _username.text = login.username;
              _password.text = login.password;
            },
          ),
        TextButton(
          onPressed: () async {
            if (await confirm(context, context.text.demoResetConfirm)) {
              server.reset();
            }
          },
          child: Text(context.text.demoReset),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  Text(
                    'Sribees Wholesale',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _username,
                    autocorrect: false,
                    textInputAction: TextInputAction.next,
                    validator: requiredField(context),
                    decoration: InputDecoration(labelText: text.username),
                  ),
                  PasswordField(controller: _password, label: text.password),
                  ActionButton(label: text.login, onPressed: _login),
                  const Center(child: LanguagePicker()),
                  if (ref.watch(demoServerProvider) case final server?)
                    _demoLogins(server),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.validator,
  });

  final TextEditingController controller;
  final String label;
  final String? Function(String?)? validator;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: widget.controller,
    obscureText: _hidden,
    autocorrect: false,
    enableSuggestions: false,
    validator:
        widget.validator ??
        (value) => value!.isEmpty ? context.text.required : null,
    decoration: InputDecoration(
      labelText: widget.label,
      suffixIcon: IconButton(
        icon: Icon(_hidden ? Icons.visibility : Icons.visibility_off),
        onPressed: () => setState(() => _hidden = !_hidden),
      ),
    ),
  );
}

class LanguagePicker extends ConsumerWidget {
  const LanguagePicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SegmentedButton<String>(
    segments: const [
      ButtonSegment(value: 'si', label: Text('සිංහල')),
      ButtonSegment(value: 'en', label: Text('English')),
    ],
    selected: {ref.watch(languageProvider).languageCode},
    onSelectionChanged: (chosen) =>
        ref.read(languageProvider.notifier).choose(chosen.single),
  );
}
