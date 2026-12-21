import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:findway_mobile/core/network/auth_interceptor.dart';

// ============================================================
// FINDWAY — MOCK HTTP TRANSPORT
// Подмена транспортного слоя без реального подключения к API.
// ============================================================

class MockHttpAdapter implements HttpClientAdapter {
  int statusCode = 200;

  RequestOptions? lastRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;

    return ResponseBody.fromString(
      '{}',
      statusCode,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

// ============================================================
// AUTH INTERCEPTOR — REGRESSION TESTS
// ============================================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;
  late Dio dio;
  late MockHttpAdapter adapter;

  int sessionExpiredCalls = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});

    prefs = await SharedPreferences.getInstance();

    sessionExpiredCalls = 0;

    dio = Dio(
      BaseOptions(
        baseUrl: 'https://findway.test',
        validateStatus: (status) => status != null && status < 500,
      ),
    );

    adapter = MockHttpAdapter();

    dio.httpClientAdapter = adapter;

    dio.interceptors.add(
      AuthInterceptor(
        prefs: prefs,
        onUnauthenticated: () {
          sessionExpiredCalls++;
        },
      ),
    );
  });

  tearDown(() {
    dio.close(force: true);
  });

  // ==========================================================
  // AUTHORIZATION HEADERS
  // ==========================================================

  group('Authorization headers', () {
    test('Bearer token is attached', () async {
      await prefs.setString('auth_token', 'test-token');

      await dio.get('/api/v1/profile');

      expect(
        adapter.lastRequest!.headers['Authorization'],
        'Bearer test-token',
      );
    });

    test('Missing token produces no Authorization header', () async {
      await dio.get('/api/v1/profile');

      expect(
        adapter.lastRequest!.headers['Authorization'],
        isNull,
      );
    });

    test('Empty token is ignored', () async {
      await prefs.setString('auth_token', '');

      await dio.get('/api/v1/profile');

      expect(
        adapter.lastRequest!.headers['Authorization'],
        isNull,
      );
    });

    test('Whitespace token is ignored', () async {
      await prefs.setString('auth_token', '   ');

      await dio.get('/api/v1/profile');

      expect(
        adapter.lastRequest!.headers['Authorization'],
        isNull,
      );
    });

    test('Token is trimmed before transmission', () async {
      await prefs.setString('auth_token', '  test-token  ');

      await dio.get('/api/v1/profile');

      expect(
        adapter.lastRequest!.headers['Authorization'],
        'Bearer test-token',
      );
    });

    test('Google OAuth excludes Rails token', () async {
      await prefs.setString('auth_token', 'test-token');

      await dio.post('/api/v1/auth/google');

      expect(
        adapter.lastRequest!.headers['Authorization'],
        isNull,
      );
    });
  });

  // ==========================================================
  // SESSION EXPIRATION
  // ==========================================================

  group('Session expiration', () {
    test('Protected endpoint 401 expires session', () async {
      await prefs.setString('auth_token', 'test-token');

      adapter.statusCode = 401;

      final response = await dio.get('/api/v1/profile');

      expect(response.statusCode, 401);
      expect(sessionExpiredCalls, 1);
    });

    test('401 without token does not expire session', () async {
      adapter.statusCode = 401;

      await dio.get('/api/v1/profile');

      expect(sessionExpiredCalls, 0);
    });

    test('401 through Dio onError expires session', () async {
      await prefs.setString('auth_token', 'test-token');

      adapter.statusCode = 401;

      await expectLater(
        dio.get(
          '/api/v1/profile',
          options: Options(
            validateStatus: (status) => status == 200,
          ),
        ),
        throwsA(isA<DioException>()),
      );

      expect(sessionExpiredCalls, 1);
    });
  });

  // ==========================================================
  // AUTH ENDPOINT EXCLUSIONS
  // ==========================================================

  group('Authentication endpoint exclusions', () {
    for (final endpoint in [
      '/api/v1/auth/login',
      '/api/v1/auth/google',
      '/api/v1/auth/logout',
    ]) {
      test('401 excluded for $endpoint', () async {
        await prefs.setString('auth_token', 'test-token');

        adapter.statusCode = 401;

        await dio.post(endpoint);

        expect(sessionExpiredCalls, 0);
      });
    }
  });

  // ==========================================================
  // HTTP ERROR HANDLING
  // ==========================================================

  group('HTTP error handling', () {
    for (final status in [400, 403, 404, 422, 429]) {
      test('HTTP $status preserves session', () async {
        await prefs.setString('auth_token', 'test-token');

        adapter.statusCode = status;

        final response = await dio.get('/api/v1/profile');

        expect(response.statusCode, status);
        expect(sessionExpiredCalls, 0);
        expect(prefs.getString('auth_token'), 'test-token');
      });
    }

    test('HTTP 500 preserves session', () async {
      await prefs.setString('auth_token', 'test-token');

      adapter.statusCode = 500;

      await expectLater(
        dio.get('/api/v1/profile'),
        throwsA(isA<DioException>()),
      );

      expect(sessionExpiredCalls, 0);
      expect(prefs.getString('auth_token'), 'test-token');
    });
  });
}
