import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'models.dart';

/// Set for each build: flutter build apk --dart-define=API_BASE_URL=https://...
/// The default reaches a server on the same computer as an Android emulator.
const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.0.2.2:8000',
);

String mediaUrl(String path) => '$apiBaseUrl$path';

class ApiException implements Exception {
  const ApiException(this.code, [this.details = const {}]);

  static const noConnection = 'no_connection';

  final String code;
  final Json details;

  @override
  String toString() => 'ApiException($code)';
}

class Api {
  Api(this._dio);

  final Dio _dio;
  String? token;
  void Function()? onSessionEnded;

  Future<Json> get(String path, [Map<String, Object?> query = const {}]) =>
      _send('GET', path, query: query);

  Future<Json> post(String path, [Object? body]) =>
      _send('POST', path, body: body);

  Future<Json> patch(String path, Object body) =>
      _send('PATCH', path, body: body);

  Future<Json> put(String path, Object body) => _send('PUT', path, body: body);

  Future<Json> _send(
    String method,
    String path, {
    Map<String, Object?> query = const {},
    Object? body,
  }) async {
    final sentToken = token;
    try {
      final response = await _dio.request<dynamic>(
        '/api/v1$path',
        data: body,
        queryParameters: {
          for (final MapEntry(:key, :value) in query.entries) key: ?value,
        },
        options: Options(
          method: method,
          headers: {
            if (sentToken != null) 'Authorization': 'Bearer $sentToken',
          },
        ),
      );
      final data = response.data;
      return data is Json ? data : const {};
    } on DioException catch (error) {
      final response = error.response;
      if (response == null) {
        throw const ApiException(ApiException.noConnection);
      }
      final data = response.data;
      final detail = data is Json ? data['detail'] : null;
      if (detail is! Json) throw const ApiException('unknown');
      final code = detail['code'] as String;
      if (code == 'login_required' && sentToken != null && sentToken == token) {
        onSessionEnded?.call();
      }
      throw ApiException(code, detail);
    }
  }
}

/// Names a change. Sending the same thing again keeps the name, so that a retry
/// after a lost signal counts once.
class RequestId {
  String? _sent;
  String _id = '';

  Json addTo(Json body) {
    final content = jsonEncode(body);
    if (_sent != content) {
      _sent = content;
      _id = const Uuid().v4();
    }
    return {...body, 'client_request_id': _id};
  }

  /// It worked. The same thing again is a new change now.
  void done() => _sent = null;
}

final apiProvider = Provider<Api>(
  (ref) => Api(
    Dio(
      BaseOptions(
        baseUrl: apiBaseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
        sendTimeout: const Duration(seconds: 60),
      ),
    ),
  ),
);

/// Goes up after every change, so that open lists load again.
class DataVersion extends Notifier<int> {
  @override
  int build() => 0;

  void changed() => state++;

  /// Waits for a change and loads the lists again. Also after an error: the
  /// server may have done the work although its answer was lost on the way.
  Future<Json> afterwards(Future<Json> change) async {
    try {
      return await change;
    } finally {
      changed();
    }
  }
}

final dataVersionProvider = NotifierProvider<DataVersion, int>(DataVersion.new);
