import 'package:dio/dio.dart' as dio;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:findway_mobile/main.dart' show FindWayApp;
import 'package:findway_mobile/injection_container.dart' as di;

import 'package:findway_mobile/features/auth/data/repositories/auth_repository.dart';
import 'package:findway_mobile/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:findway_mobile/features/auth/presentation/pages/login_page.dart';

// ============================================================
// FINDWAY MOBILE — TEST AUTH REPOSITORY
// Изолируем авторизацию от реального Rails API и Google OAuth.
// ============================================================

class FakeAuthRepository extends Fake implements AuthRepository {
  // ==========================================================
  // MOCK RAILS API — AUTH TRANSLATIONS
  // Исключаем реальные HTTP-запросы во время тестирования.
  // ==========================================================

  int translationRequests = 0;
  final List<String> unexpectedRequests = [];

  @override
  late final dio.Dio client = _createMockClient();

  dio.Dio _createMockClient() {
    final client = dio.Dio(
      dio.BaseOptions(
        baseUrl: 'https://findway.test',
      ),
    );

    client.interceptors.add(
      dio.InterceptorsWrapper(
        onRequest: (options, handler) {
          final isAuthTranslations = options.method == 'GET' &&
              options.path == '/api/v1/search/new_meta' &&
              options.queryParameters['scope'] == 'auth' &&
              options.queryParameters['locale'] == 'pl';

          if (isAuthTranslations) {
            translationRequests++;

            handler.resolve(
              dio.Response<dynamic>(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'translations': {
                    'locale_code': 'pl',
                    'errors.server': 'Błąd serwera',
                    'errors.network': 'Błąd połączenia',
                    'devise.failure.invalid': 'Nieprawidłowy e-mail lub hasło',
                    'auth.google.cancelled': 'Logowanie anulowane',
                  },
                },
              ),
            );

            return;
          }

          // Запрещаем обращения к неизвестным endpoint.
          unexpectedRequests.add(
            '${options.method} ${options.path}',
          );

          handler.reject(
            dio.DioException(
              requestOptions: options,
              error: 'Unexpected HTTP request in widget test',
            ),
          );
        },
      ),
    );

    return client;
  }

  bool validToken;
  int tokenChecks = 0;
  int clearCalls = 0;

  FakeAuthRepository({this.validToken = false});

  @override
  Future<bool> hasValidToken() async {
    tokenChecks++;
    return validToken;
  }

  @override
  Future<void> clearToken() async {
    clearCalls++;
    validToken = false;
  }
}

// ============================================================
// TEST SUITE
// ============================================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Изолированная инициализация перед каждым тестом.
  setUp(() async {
    await di.sl.reset();

    SharedPreferences.setMockInitialValues({
      'locale': 'pl',
    });

    await di.init();
  });

  // Освобождение зарегистрированных зависимостей.
  tearDown(() async {
    await di.sl.reset();
  });

  // Подмена репозитория до создания lazy singleton AuthBloc.
  Future<AuthBloc> prepareAuth(
    FakeAuthRepository repository,
  ) async {
    await di.sl.unregister<AuthRepository>();

    di.sl.registerSingleton<AuthRepository>(repository);

    final bloc = di.sl<AuthBloc>();

    addTearDown(bloc.close);

    return bloc;
  }

  // ==========================================================
  // 1. DEPENDENCY INJECTION
  // ==========================================================

  test('Dependency injection registers core services', () {
    expect(di.sl.isRegistered<AuthBloc>(), isTrue);

    expect(
      di.sl.isRegistered<AuthRepository>(),
      isTrue,
    );

    expect(
      di.sl.isRegistered<SharedPreferences>(),
      isTrue,
    );

    expect(
      di.sl.isRegistered<di.LocaleRepository>(),
      isTrue,
    );
  });

  // ==========================================================
  // 2. APPLICATION STARTUP
  // ==========================================================

  testWidgets(
    'FindWay opens LoginPage without authentication',
    (WidgetTester tester) async {
      final repository = FakeAuthRepository();

      final bloc = await prepareAuth(repository);

      await tester.pumpWidget(const FindWayApp());

      await tester.pump();

      await tester.pump(
        const Duration(milliseconds: 100),
      );

      expect(tester.takeException(), isNull);
      expect(repository.tokenChecks, 1);
      expect(repository.translationRequests, 1);
      expect(repository.unexpectedRequests, isEmpty);

      expect(bloc.state, isA<AuthInitial>());
      expect(find.byType(MaterialApp), findsOneWidget);
      expect(find.byType(LoginPage), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  // ==========================================================
  // 3. AUTHENTICATED SESSION
  // ==========================================================

  test('Valid token restores authenticated session', () async {
    final repository = FakeAuthRepository(
      validToken: true,
    );

    final bloc = await prepareAuth(repository);

    final nextState = bloc.stream.first.timeout(
      const Duration(seconds: 3),
    );

    bloc.add(CheckAuthStatus());

    expect(await nextState, isA<AuthAuthenticated>());
    expect(repository.tokenChecks, 1);
  });

  // ==========================================================
  // 4. SESSION EXPIRATION
  // ==========================================================

  test('Expired session clears token and signs out', () async {
    final repository = FakeAuthRepository(
      validToken: true,
    );

    final bloc = await prepareAuth(repository);

    final authenticated = bloc.stream.first.timeout(
      const Duration(seconds: 3),
    );

    bloc.add(CheckAuthStatus());

    expect(await authenticated, isA<AuthAuthenticated>());

    final signedOut = bloc.stream.first.timeout(
      const Duration(seconds: 3),
    );

    bloc.add(SessionExpired());

    expect(await signedOut, isA<AuthInitial>());
    expect(repository.validToken, isFalse);
    expect(repository.clearCalls, 1);
  });

  // ==========================================================
  // 5. LOCALIZATION
  // ==========================================================

  test('LocaleRepository preserves selected language', () {
    final locale = di.sl<di.LocaleRepository>();

    expect(locale.getCachedLocale(), 'pl');
  });

  // ==========================================================
  // 6. LEGACY LOCALE MIGRATION
  // ==========================================================

  test('Legacy Czech locale migrates from cz to cs', () async {
    final prefs = di.sl<SharedPreferences>();

    final locale = di.sl<di.LocaleRepository>();

    await prefs.setString('locale', 'cz');

    await locale.ensureInitialized();

    expect(prefs.getString('locale'), 'cs');
    expect(locale.getCachedLocale(), 'cs');
  });
}
