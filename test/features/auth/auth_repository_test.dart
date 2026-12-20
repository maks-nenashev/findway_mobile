import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:findway_mobile/features/auth/data/repositories/auth_repository.dart';

// ============================================================
// FINDWAY — AUTH REPOSITORY REGRESSION TESTS
// Реальный AuthRepository, изолированный HTTP-клиент.
// ============================================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;
  late Dio dio;
  late AuthRepository repository;

  late int statusCode;
  late Map<String, dynamic> responseBody;
  late Map<String, List<String>> responseHeaders;

  RequestOptions? lastRequest;
  bool networkFailure = false;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});

    prefs = await SharedPreferences.getInstance();

    statusCode = 200;
    responseBody = {};
    responseHeaders = {};
    networkFailure = false;
    lastRequest = null;

    dio = Dio(
      BaseOptions(
        baseUrl: 'https://findway.test',
        validateStatus: (status) => status != null && status < 500,
      ),
    );

    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          lastRequest = options;

          if (networkFailure) {
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.connectionError,
                error: 'Simulated network failure',
              ),
            );

            return;
          }

          final response = Response<dynamic>(
            requestOptions: options,
            statusCode: statusCode,
            data: responseBody,
            headers: Headers.fromMap(responseHeaders),
          );

          if (statusCode >= 500) {
            handler.reject(
              DioException(
                requestOptions: options,
                response: response,
                type: DioExceptionType.badResponse,
              ),
            );

            return;
          }

          handler.resolve(response);
        },
      ),
    );

    repository = AuthRepository(
      client: dio,
      prefs: prefs,
    );
  });

  tearDown(() {
    dio.close(force: true);
  });

  // ==========================================================
  // TOKEN STORAGE
  // ==========================================================

  group('Token storage', () {
    test('Missing token returns false', () async {
      expect(await repository.hasValidToken(), isFalse);
    });

    test('Empty token returns false', () async {
      await prefs.setString('auth_token', '');

      expect(await repository.hasValidToken(), isFalse);
    });

    test('Whitespace token returns false', () async {
      await prefs.setString('auth_token', '   ');

      expect(await repository.hasValidToken(), isFalse);
    });

    test('Stored token returns true', () async {
      await prefs.setString('auth_token', 'test-token');

      expect(await repository.hasValidToken(), isTrue);
    });

    test('Clear token removes stored credentials', () async {
      await prefs.setString('auth_token', 'test-token');

      await repository.clearToken();

      expect(prefs.getString('auth_token'), isNull);
      expect(await repository.hasValidToken(), isFalse);
    });
  });

  // ==========================================================
  // EMAIL LOGIN
  // ==========================================================

  group('Email authentication', () {
    test('HTTP 200 saves JSON token', () async {
      responseBody = {'token': 'rails-token'};

      await repository.login('user@example.test', 'password');

      expect(prefs.getString('auth_token'), 'rails-token');
      expect(lastRequest!.method, 'POST');
      expect(lastRequest!.path, '/api/v1/auth/login');
    });

    test('HTTP 201 saves token', () async {
      statusCode = 201;
      responseBody = {'token': 'created-token'};

      await repository.login('user@example.test', 'password');

      expect(prefs.getString('auth_token'), 'created-token');
    });

    test('Bearer token is extracted from response header', () async {
      responseHeaders = {
        'authorization': ['Bearer header-token'],
      };

      await repository.login('user@example.test', 'password');

      expect(prefs.getString('auth_token'), 'header-token');
    });

    test('JSON token has priority over header token', () async {
      responseBody = {'token': 'json-token'};

      responseHeaders = {
        'authorization': ['Bearer header-token'],
      };

      await repository.login('user@example.test', 'password');

      expect(prefs.getString('auth_token'), 'json-token');
    });

    test('JSON token is trimmed', () async {
      responseBody = {'token': '  rails-token  '};

      await repository.login('user@example.test', 'password');

      expect(prefs.getString('auth_token'), 'rails-token');
    });

    test('Email is trimmed before submission', () async {
      responseBody = {'token': 'test-token'};

      await repository.login(
        '  user@example.test  ',
        'password',
      );

      expect(
        lastRequest!.data['email'],
        'user@example.test',
      );
    });

    test('Successful response without token is rejected', () async {
      responseBody = {};

      await expectLater(
        repository.login('user@example.test', 'password'),
        throwsA(
          predicate(
            (error) => error.toString().contains(
                  AuthRepository.railsTokenMissingKey,
                ),
          ),
        ),
      );
    });
  });

  // ==========================================================
  // HTTP ERROR MAPPING
  // ==========================================================

  group('Authentication error mapping', () {
    for (final status in [401, 403, 422]) {
      test('HTTP $status maps to invalid credentials', () async {
        statusCode = status;

        await expectLater(
          repository.login('user@example.test', 'password'),
          throwsA(
            predicate(
              (error) => error.toString().contains(
                    AuthRepository.invalidCredentialsKey,
                  ),
            ),
          ),
        );
      });
    }

    test('HTTP 500 maps to server error', () async {
      statusCode = 500;

      await expectLater(
        repository.login('user@example.test', 'password'),
        throwsA(
          predicate(
            (error) => error.toString().contains(
                  AuthRepository.serverErrorKey,
                ),
          ),
        ),
      );
    });

    test('Connection failure maps to network error', () async {
      networkFailure = true;

      await expectLater(
        repository.login('user@example.test', 'password'),
        throwsA(
          predicate(
            (error) => error.toString().contains(
                  AuthRepository.networkErrorKey,
                ),
          ),
        ),
      );
    });
  });

  // ==========================================================
  // REGISTRATION
  // ==========================================================

  group('User registration', () {
    test('Registration returns confirmation key', () async {
      statusCode = 201;

      final result = await repository.register(
        'TestUser',
        'user@example.test',
        'password',
        'password',
        true,
      );

      expect(result, AuthRepository.registrationPendingKey);

      expect(lastRequest!.path, '/users.json');

      expect(
        lastRequest!.data['user']['terms_accepted'],
        isTrue,
      );
    });

    test('HTTP 422 maps to registration error', () async {
      statusCode = 422;

      await expectLater(
        repository.register(
          'TestUser',
          'user@example.test',
          'password',
          'password',
          true,
        ),
        throwsA(
          predicate(
            (error) => error.toString().contains(
                  AuthRepository.registrationInvalidKey,
                ),
          ),
        ),
      );
    });
  });

  // ==========================================================
  // REGRESSION — STALE TOKEN
  // Этот тест проверяет потенциальный дефект авторизации.
  // ==========================================================

  group('Session integrity', () {
    test('Old token must not validate a new login', () async {
      await prefs.setString('auth_token', 'old-session-token');

      statusCode = 200;
      responseBody = {};

      await expectLater(
        repository.login('another@example.test', 'password'),
        throwsA(
          predicate(
            (error) => error.toString().contains(
                  AuthRepository.railsTokenMissingKey,
                ),
          ),
        ),
      );
    });
  });
}
