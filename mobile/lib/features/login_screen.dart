import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/session.dart';
import '../core/widgets.dart';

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
