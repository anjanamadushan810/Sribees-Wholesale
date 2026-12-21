import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import 'core/api.dart';
import 'core/session.dart';
import 'core/theme.dart';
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
  late final AppLifecycleListener _lifecycle;
  DateTime? _hiddenAt;

  @override
  void initState() {
    super.initState();
    // Orders and stock change on other phones while this one is in a pocket.
    _lifecycle = AppLifecycleListener(
      onHide: () => _hiddenAt = DateTime.now(),
      onShow: () {
        final hiddenAt = _hiddenAt;
        if (hiddenAt != null &&
            DateTime.now().difference(hiddenAt) > const Duration(minutes: 1)) {
          ref.read(dataVersionProvider.notifier).changed();
        }
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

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
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigator,
      locale: ref.watch(languageProvider),
      supportedLocales: AppText.supportedLocales,
      localizationsDelegates: AppText.localizationsDelegates,
      theme: appTheme(),
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.4,
        child: ref.watch(demoServerProvider) == null
            ? child!
            : _DemoFrame(child: child!),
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

/// A thin line above every page. A corner ribbon would cover the buttons.
class _DemoFrame extends StatelessWidget {
  const _DemoFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: Material(
      color: AppColors.ink,
      child: Column(
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                'DEMO',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: Colors.white),
              ),
            ),
          ),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: child,
            ),
          ),
        ],
      ),
    ),
  );
}
