import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:findway_mobile/core/network/auth_interceptor.dart';
import 'package:findway_mobile/features/auth/data/repositories/auth_repository.dart';
import 'package:findway_mobile/features/auth/presentation/bloc/auth_bloc.dart';

import '../../core/network/auth_interceptor_test.dart' show MockHttpAdapter;

// ============================================================
// FINDWAY — TOKEN-BOUND SESSION EXPIRATION
// ============================================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences prefs;
  late Dio dio;
  late AuthRepository repository;
  late AuthBloc bloc;
  late MockHttpAdapter adapter;

  const timeout = Duration(seconds: 3);

  Future<void> flush() async {
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }

  Future<void> restoreSession() async {
    final completed = bloc.stream
        .firstWhere((state) => state is AuthAuthenticated)
        .timeout(timeout);

    bloc.add(CheckAuthStatus());

    await completed;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});

    prefs = await SharedPreferences.getInstance();

    dio = Dio(
      BaseOptions(
        baseUrl: 'https://findway.test',
        validateStatus: (status) => status != null && status < 500,
      ),
    );

    adapter = MockHttpAdapter();

    dio.httpClientAdapter = adapter;

    repository = AuthRepository(
      client: dio,
      prefs: prefs,
    );

    bloc = AuthBloc(repository: repository);

    dio.interceptors.add(
      AuthInterceptor(
        prefs: prefs,
        onUnauthenticatedForToken: (token) {
          bloc.add(
            SessionExpired(expectedToken: token),
          );
        },
      ),
    );
  });

  tearDown(() async {
    await bloc.close();
    dio.close(force: true);
  });

  // ==========================================================
  // CONDITIONAL STORAGE MUTATION
  // ==========================================================

  group('Session storage isolation', () {
    test('Old credentials cannot clear new token', () async {
      await prefs.setString('auth_token', 'session-B');

      final cleared = await repository.clearTokenIfMatches(
        'session-A',
      );

      expect(cleared, isFalse);
      expect(
        prefs.getString('auth_token'),
        'session-B',
      );
    });

    test('Matching credentials are cleared', () async {
      await prefs.setString('auth_token', 'session-A');

      final cleared = await repository.clearTokenIfMatches(
        'session-A',
      );

      expect(cleared, isTrue);
      expect(prefs.getString('auth_token'), isNull);
      expect(await repository.hasValidToken(), isFalse);
    });

    test('Missing credentials cannot trigger invalidation', () async {
      final cleared = await repository.clearTokenIfMatches(
        'session-A',
      );

      expect(cleared, isFalse);
      expect(prefs.getString('auth_token'), isNull);
    });
  });

  // ==========================================================
  // AUTH BLOC INTEGRATION
  // ==========================================================

  group('Session expiration integration', () {
    test('Stale expiration event preserves active session', () async {
      await prefs.setString('auth_token', 'session-B');

      await restoreSession();

      bloc.add(
        const SessionExpired(
          expectedToken: 'session-A',
        ),
      );

      await flush();

      expect(bloc.state, isA<AuthAuthenticated>());
      expect(
        prefs.getString('auth_token'),
        'session-B',
      );
    });

    test('Current HTTP 401 expires session end to end', () async {
      await prefs.setString('auth_token', 'session-A');

      await restoreSession();

      adapter.statusCode = 401;

      final completed = bloc.stream
          .firstWhere((state) => state is AuthInitial)
          .timeout(timeout);

      final response = await dio.get('/api/v1/profile');

      expect(response.statusCode, 401);

      await completed;

      expect(prefs.getString('auth_token'), isNull);
      expect(bloc.state, isA<AuthInitial>());
    });

    test('Explicit expiration preserves legacy contract', () async {
      await prefs.setString('auth_token', 'session-A');

      await restoreSession();

      final completed = bloc.stream
          .firstWhere((state) => state is AuthInitial)
          .timeout(timeout);

      bloc.add(const SessionExpired());

      await completed;

      expect(prefs.getString('auth_token'), isNull);
      expect(bloc.state, isA<AuthInitial>());
    });
  });
}
