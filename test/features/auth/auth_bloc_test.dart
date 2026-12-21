import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/auth/data/repositories/auth_repository.dart';
import 'package:findway_mobile/features/auth/presentation/bloc/auth_bloc.dart';

// ============================================================
// FINDWAY MOBILE — AUTH BLOC REGRESSION TESTS
// Изолированная проверка бизнес-логики авторизации.
// ============================================================

class FakeAuthRepository extends Fake implements AuthRepository {
  Object? loginError;

  int loginCalls = 0;

  String? lastEmail;
  String? lastPassword;

  @override
  Future<void> login(String email, String password) async {
    loginCalls++;

    lastEmail = email;
    lastPassword = password;

    if (loginError != null) {
      throw loginError!;
    }
  }
}

// ============================================================
// TEST SUITE
// ============================================================

void main() {
  late FakeAuthRepository repository;
  late AuthBloc bloc;

  setUp(() {
    repository = FakeAuthRepository();

    bloc = AuthBloc(
      repository: repository,
    );
  });

  tearDown(() async {
    await bloc.close();
  });

  // ==========================================================
  // Вспомогательный метод проверки переходов состояний.
  // ==========================================================

  Future<List<AuthState>> performLogin() async {
    final states = <AuthState>[];

    final subscription = bloc.stream.listen(states.add);

    final completed = bloc.stream
        .firstWhere(
          (state) => state is AuthAuthenticated || state is AuthError,
        )
        .timeout(const Duration(seconds: 3));

    try {
      bloc.add(
        const LoginSubmitted(
          'user@example.test',
          'test-password',
        ),
      );

      await completed;

      return states;
    } finally {
      await subscription.cancel();
    }
  }

  // ==========================================================
  // 1. INITIAL STATE
  // ==========================================================

  group('AuthBloc — initial state', () {
    test('Initial state is AuthInitial', () {
      expect(bloc.state, isA<AuthInitial>());
      expect(repository.loginCalls, 0);
    });
  });

  // ==========================================================
  // 2. SUCCESSFUL AUTHENTICATION
  // ==========================================================

  group('AuthBloc — successful login', () {
    test('Login emits Loading and Authenticated', () async {
      final states = await performLogin();

      expect(
        states,
        [
          AuthLoading(),
          AuthAuthenticated(),
        ],
      );

      expect(bloc.state, isA<AuthAuthenticated>());
    });

    test('Repository receives correct credentials', () async {
      await performLogin();

      expect(repository.lastEmail, 'user@example.test');
      expect(repository.lastPassword, 'test-password');
    });

    test('Login invokes repository exactly once', () async {
      await performLogin();

      expect(repository.loginCalls, 1);
    });
  });

  // ==========================================================
  // 3. AUTHENTICATION ERROR MAPPING
  // ==========================================================

  group('AuthBloc — login errors', () {
    final errorKeys = <String>[
      AuthRepository.invalidCredentialsKey,
      AuthRepository.networkErrorKey,
      AuthRepository.serverErrorKey,
      AuthRepository.railsTokenMissingKey,
    ];

    for (final key in errorKeys) {
      test('Preserves translation key: $key', () async {
        repository.loginError = Exception(key);

        final states = await performLogin();

        expect(
          states,
          [
            AuthLoading(),
            AuthError(key),
          ],
        );

        expect(repository.loginCalls, 1);
      });
    }
  });

  // ==========================================================
  // 4. UNKNOWN ERROR HANDLING
  // ==========================================================

  group('AuthBloc — unknown errors', () {
    test('Unknown exception maps to generic server error', () async {
      repository.loginError = Exception(
        'Unexpected internal failure',
      );

      final states = await performLogin();

      expect(
        states,
        [
          AuthLoading(),
          const AuthError(AuthRepository.serverErrorKey),
        ],
      );
    });

    test('Internal error details are not exposed to UI', () async {
      repository.loginError = StateError(
        'Internal database connection failure',
      );

      await performLogin();

      expect(bloc.state, isA<AuthError>());

      final state = bloc.state as AuthError;

      expect(state.message, AuthRepository.serverErrorKey);

      expect(
        state.message,
        isNot(contains('database')),
      );
    });
  });

  // ==========================================================
  // 5. RECOVERY AFTER FAILED LOGIN
  // ==========================================================

  group('AuthBloc — recovery', () {
    test('Successful retry after failed login', () async {
      repository.loginError = Exception(
        AuthRepository.invalidCredentialsKey,
      );

      await performLogin();

      expect(bloc.state, isA<AuthError>());

      repository.loginError = null;

      final states = await performLogin();

      expect(
        states,
        [
          AuthLoading(),
          AuthAuthenticated(),
        ],
      );

      expect(repository.loginCalls, 2);
    });
  });
}
