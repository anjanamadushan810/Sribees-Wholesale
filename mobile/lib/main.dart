import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import 'core/api.dart';
import 'core/session.dart';
import 'demo/demo_server.dart';
import 'features/admin/admin_home.dart';
import 'features/login_screen.dart';
import 'features/shop/shop_home.dart';
import 'l10n/app_localizations.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [
        preferencesProvider.overrideWithValue(preferences),
        if (isDemoBuild) ...demoOverrides(DemoServer(preferences)),
      ],
      child: const SribeesWholesaleApp(),
    ),
  );
}

/// Answers every request inside the phone.
List<Override> demoOverrides(DemoServer server) => [
  demoServerProvider.overrideWithValue(server),
  apiProvider.overrideWithValue(Api(Dio()..httpClientAdapter = server)),
];

class SribeesWholesaleApp extends ConsumerStatefulWidget {
  const SribeesWholesaleApp({super.key});

  @override
  ConsumerState<SribeesWholesaleApp> createState() =>
      _SribeesWholesaleAppState();
}

class _SribeesWholesaleAppState extends ConsumerState<SribeesWholesaleApp> {
  final _navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    // After a logout, no screen of the old user may stay open.
    ref.listen(sessionProvider, (before, now) {
      if (before?.value?.id != now.value?.id) {
        _navigator.currentState?.popUntil((route) => route.isFirst);
      }
    });
    final user = session.value;
    return MaterialApp(
      title: 'Sribees Wholesale',
      navigatorKey: _navigator,
      locale: ref.watch(languageProvider),
      supportedLocales: AppText.supportedLocales,
      localizationsDelegates: AppText.localizationsDelegates,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF1B6E3C),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(minimumSize: const Size(64, 48)),
        ),
      ),
      builder: (context, child) => ref.watch(demoServerProvider) == null
          ? child!
          : Banner(
              message: 'DEMO',
              location: BannerLocation.topEnd,
              child: child,
            ),
      home: session.isLoading && user == null
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : user == null
          ? const LoginScreen()
          : user.isAdmin
          ? AdminHome(key: ValueKey(user.id))
          : ShopHome(key: ValueKey(user.id)),
    );
  }
}
