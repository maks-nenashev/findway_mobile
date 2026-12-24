import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:findway_mobile/core/network/auth_interceptor.dart';

// ============================================================
// FINDWAY — SESSION ISOLATION AT HTTP TRANSPORT BOUNDARY
// ============================================================

class DelayedHttpAdapter implements HttpClientAdapter {
  final started = Completer<RequestOptions>();

  final response = Completer<ResponseBody>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    started.complete(options);

    return response.future;
  }

  void rejectUnauthorized() {
    response.complete(
      ResponseBody.fromString(
        '{"error":"Unauthorized"}',
        401,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      ),
    );
  }

  @override
  void close({bool force = false}) {
    if (!response.isCompleted) {
      response.complete(
        ResponseBody.fromString(
          '{}',
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        ),
      );
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;
  late Dio dio;
  late DelayedHttpAdapter adapter;

  int expirationCalls = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});

    prefs = await SharedPreferences.getInstance();

    expirationCalls = 0;

    dio = Dio(
      BaseOptions(
        baseUrl: 'https://findway.test',
      ),
    );

    adapter = DelayedHttpAdapter();

    dio.httpClientAdapter = adapter;

    dio.interceptors.add(
      AuthInterceptor(
        prefs: prefs,
        onUnauthenticated: () {
          expirationCalls++;
        },
      ),
    );
  });

  tearDown(() {
    dio.close(force: true);
  });

  // ==========================================================
  // CONTROLLED SESSION TRANSITION
  // ==========================================================

  Future<void> verifySession({
    required String? originalToken,
    required String? currentToken,
    required bool strictStatus,
    required int expectedExpirationCalls,
  }) async {
    if (originalToken != null) {
      await prefs.setString(
        'auth_token',
        originalToken,
      );
    }

    final future = dio.get<dynamic>(
      '/api/v1/profile',
      options: Options(
        validateStatus: strictStatus
            ? (status) => status == 200
            : (status) => status != null && status < 500,
      ),
    );

    // Observe the response before releasing the HTTP adapter.
    final completed = expectLater(
      future,
      strictStatus
          ? throwsA(isA<DioException>())
          : completion(
              isA<Response<dynamic>>().having(
                (response) => response.statusCode,
                'statusCode',
                401,
              ),
            ),
    );

    final request = await adapter.started.future.timeout(
      const Duration(seconds: 3),
    );

    expect(
      request.headers['Authorization'],
      originalToken == null ? isNull : 'Bearer $originalToken',
    );

    // Simulate logout, login or token rotation while
    // the original network request remains pending.
    if (currentToken == null) {
      await prefs.remove('auth_token');
    } else {
      await prefs.setString(
        'auth_token',
        currentToken,
      );
    }

    adapter.rejectUnauthorized();

    await completed;

    expect(
      expirationCalls,
      expectedExpirationCalls,
      reason: 'HTTP response must affect only its own session',
    );

    expect(
      prefs.getString('auth_token'),
      currentToken,
    );
  }

  // ==========================================================
  // ON RESPONSE AND ON ERROR
  // ==========================================================

  for (final strictStatus in [false, true]) {
    final mode = strictStatus ? 'onError' : 'onResponse';

    group('AuthInterceptor session isolation — $mode', () {
      test('Old token 401 cannot expire new session', () async {
        await verifySession(
          originalToken: 'session-A-token',
          currentToken: 'session-B-token',
          strictStatus: strictStatus,
          expectedExpirationCalls: 0,
        );
      });

      test('Guest request cannot expire newly authenticated session', () async {
        await verifySession(
          originalToken: null,
          currentToken: 'new-session-token',
          strictStatus: strictStatus,
          expectedExpirationCalls: 0,
        );
      });

      test('Late 401 after logout is ignored', () async {
        await verifySession(
          originalToken: 'session-A-token',
          currentToken: null,
          strictStatus: strictStatus,
          expectedExpirationCalls: 0,
        );
      });

      test('Current session 401 still triggers expiration', () async {
        await verifySession(
          originalToken: 'current-session-token',
          currentToken: 'current-session-token',
          strictStatus: strictStatus,
          expectedExpirationCalls: 1,
        );
      });
    });
  }
}
