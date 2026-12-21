import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  final _button = GlobalKey<ActionButtonState>();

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
  Widget _demoLogins(DemoServer server) => AppCard(
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            context.text.demoTitle,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        const SizedBox(height: 6),
        for (final login in demoLogins)
          ListTile(
            leading: IconTile(
              login.role == 'Admin'
                  ? Icons.admin_panel_settings_outlined
                  : Icons.storefront_outlined,
            ),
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
            if (await confirm(
              context,
              context.text.demoResetConfirm,
              danger: true,
            )) {
              server.reset();
            }
          },
          child: Text(context.text.demoReset),
        ),
      ],
    ),
  );

  Widget _header(BuildContext context) => SafeArea(
    bottom: false,
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        children: [
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Image.asset(
              'assets/images/logo.png',
              excludeFromSemantics: true,
            ),
          ),
          const SizedBox(height: 14),
          FitText(
            'Sribees Wholesale',
            alignment: Alignment.center,
            style: Theme.of(context).textTheme.headlineMedium
                ?.copyWith(color: Colors.white),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: SingleChildScrollView(
          child: ColoredBox(
            color: AppColors.brand,
            child: Column(
              children: [
                _header(context),
                Container(
                  constraints: BoxConstraints(
                    minHeight: MediaQuery.sizeOf(context).height * 0.7,
                  ),
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                  decoration: const BoxDecoration(
                    color: AppColors.page,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(28),
                    ),
                  ),
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 16,
                      children: [
                        Text(
                          text.loginHint,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        TextFormField(
                          controller: _username,
                          autocorrect: false,
                          textInputAction: TextInputAction.next,
                          validator: requiredField(context),
                          decoration: InputDecoration(
                            labelText: text.username,
                            prefixIcon: const Icon(Icons.person_outline),
                          ),
                        ),
                        PasswordField(
                          controller: _password,
                          label: text.password,
                          onDone: () => _button.currentState?.run(),
                        ),
                        ActionButton(
                          key: _button,
                          label: text.login,
                          onPressed: _login,
                        ),
                        const LanguagePicker(),
                        if (ref.watch(demoServerProvider) case final server?)
                          _demoLogins(server),
                      ],
                    ),
                  ),
                ),
              ],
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
    this.onDone,
  });

  final TextEditingController controller;
  final String label;
  final String? Function(String?)? validator;
  final VoidCallback? onDone;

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
    onFieldSubmitted: (_) => widget.onDone?.call(),
    validator:
        widget.validator ??
        (value) => value!.isEmpty ? context.text.required : null,
    decoration: InputDecoration(
      labelText: widget.label,
      prefixIcon: const Icon(Icons.lock_outline),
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
    expandedInsets: EdgeInsets.zero,
    segments: const [
      ButtonSegment(value: 'si', label: Text('සිංහල')),
      ButtonSegment(value: 'en', label: Text('English')),
    ],
    selected: {ref.watch(languageProvider).languageCode},
    onSelectionChanged: (chosen) =>
        ref.read(languageProvider.notifier).choose(chosen.single),
  );
}
