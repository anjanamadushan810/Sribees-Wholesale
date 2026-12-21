import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'models.dart';

/// Replaced in main() once the settings are loaded.
final preferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError(),
);

class SessionStore {
  const SessionStore();

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );
  static const _key = 'session';

  Future<String?> read() => _storage.read(key: _key);
  Future<void> write(String value) => _storage.write(key: _key, value: value);
  Future<void> clear() => _storage.delete(key: _key);
}

final sessionStoreProvider = Provider((ref) => const SessionStore());

/// The logged-in user, or null.
class SessionController extends AsyncNotifier<User?> {
  Api get _api => ref.read(apiProvider);
  SessionStore get _store => ref.read(sessionStoreProvider);

  @override
  Future<User?> build() async {
    _api.onSessionEnded = () => _forget();
    try {
      final saved = await _store.read();
      if (saved == null) return null;
      final json = jsonDecode(saved) as Json;
      _api.token = json['token'] as String;
      return User.fromJson(json['user'] as Json);
    } on Exception {
      // The phone can lose the key of its secure storage. Log in again then.
      await _store.clear();
      return null;
    }
  }

  Future<void> login(String username, String password) async {
    await _remember(
      await _api.post('/auth/login', {
        'username': username,
        'password': password,
      }),
    );
  }

  Future<void> changePassword(String current, String next) async {
    await _remember(
      await _api.post('/auth/change-password', {
        'current_password': current,
        'new_password': next,
      }),
    );
  }

  Future<void> logout() async {
    try {
      await _api.post('/auth/logout');
    } on ApiException {
      // Logging out must also work without internet.
    }
    await _forget();
  }

  Future<void> _remember(Json response) async {
    _api.token = response['token'] as String;
    await _store.write(jsonEncode(response));
    state = AsyncData(User.fromJson(response['user'] as Json));
  }

  Future<void> _forget() async {
    _api.token = null;
    state = const AsyncData(null);
    await _store.clear();
  }
}

final sessionProvider = AsyncNotifierProvider<SessionController, User?>(
  SessionController.new,
);

class LanguageController extends Notifier<Locale> {
  static const _key = 'language';

  @override
  Locale build() =>
      Locale(ref.watch(preferencesProvider).getString(_key) ?? 'si');

  void choose(String language) {
    state = Locale(language);
    ref.read(preferencesProvider).setString(_key, language);
  }
}

final languageProvider = NotifierProvider<LanguageController, Locale>(
  LanguageController.new,
);
