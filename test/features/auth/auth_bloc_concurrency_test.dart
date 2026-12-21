import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/auth/data/repositories/auth_repository.dart';
import 'package:findway_mobile/features/auth/presentation/bloc/auth_bloc.dart';

// ============================================================
// FINDWAY — CONTROLLED ASYNC REPOSITORY
// Управляем порядком завершения асинхронных операций.
// ============================================================

class ConcurrentAuthRepository extends Fake implements AuthRepository {
  final loginStarted = Completer<void>();
  final loginResponse = Completer<void>();

  final googleStarted = Completer<void>();
  final googleResponse = Completer<void>();

  final checkStarted = Completer<void>();
  final checkResponse = Completer<bool>();

  final logoutCompleted = Completer<void>();
  final clearCompleted = Completer<void>();

  int loginCalls = 0;
  int googleCalls = 0;
  int logoutCalls = 0;
  int clearCalls = 0;

  @override
  Future<void> login(String email, String password) async {
    loginCalls++;

    if (!loginStarted.isCompleted) {
      loginStarted.complete();
    }

    await loginResponse.future;
  }

  @override
  Future<void> loginWithGoogle() async {
    googleCalls++;

    if (!googleStarted.isCompleted) {
      googleStarted.complete();
    }

    await googleResponse.future;
  }

  @override
  Future<bool> hasValidToken() async {
    if (!checkStarted.isCompleted) {
      checkStarted.complete();
    }

    return checkResponse.future;
  }

  @override
  Future<void> logout() async {
    logoutCalls++;

    if (!logoutCompleted.isCompleted) {
      logoutCompleted.complete();
    }
  }

  @override
  Future<void> clearToken() async {
    clearCalls++;

    if (!clearCompleted.isCompleted) {
      clearCompleted.complete();
    }
  }
}

// ============================================================
// AUTH BLOC — CONCURRENCY REGRESSION TESTS
// ============================================================

void main() {
  late ConcurrentAuthRepository repository;
  late AuthBloc bloc;

  const timeout = Duration(seconds: 3);

  setUp(() {
    repository = ConcurrentAuthRepository();

    bloc = AuthBloc(repository: repository);
  });

  tearDown(() async {
    if (!repository.loginResponse.isCompleted) {
      repository.loginResponse.complete();
    }

    if (!repository.googleResponse.isCompleted) {
      repository.googleResponse.complete();
    }

    if (!repository.checkResponse.isCompleted) {
      repository.checkResponse.complete(false);
    }

    await bloc.close();
  });

  // ==========================================================
  // 1. DELAYED EMAIL LOGIN AFTER LOGOUT
  // ==========================================================

  test(
    'Late email login must not restore session after logout',
    () async {
      bloc.add(
        const LoginSubmitted(
          'user@example.test',
          'test-password',
        ),
      );

      await repository.loginStarted.future.timeout(timeout);

      expect(bloc.state, isA<AuthLoading>());

      final signedOut = bloc.stream
          .firstWhere((state) => state is AuthInitial)
          .timeout(timeout);

      bloc.add(LogoutRequested());

      await signedOut;

      expect(repository.logoutCalls, 1);
      expect(bloc.state, isA<AuthInitial>());

      // Запоздалый успешный ответ Rails.
      repository.loginResponse.complete();

      await pumpEventQueue();

      expect(
        bloc.state,
        isA<AuthInitial>(),
        reason: 'Delayed email login restored a closed session',
      );
    },
  );

  // ==========================================================
  // 2. DELAYED EMAIL LOGIN AFTER SESSION EXPIRATION
  // ==========================================================

  test(
    'Late email login must not restore expired session',
    () async {
      bloc.add(
        const LoginSubmitted(
          'user@example.test',
          'test-password',
        ),
      );

      await repository.loginStarted.future.timeout(timeout);

      final expired = bloc.stream
          .firstWhere((state) => state is AuthInitial)
          .timeout(timeout);

      bloc.add(SessionExpired());

      await expired;

      expect(repository.clearCalls, 1);

      repository.loginResponse.complete();

      await pumpEventQueue();

      expect(
        bloc.state,
        isA<AuthInitial>(),
        reason: 'Delayed login restored an expired session',
      );
    },
  );

  // ==========================================================
  // 3. DELAYED GOOGLE OAUTH AFTER LOGOUT
  // ==========================================================

  test(
    'Late Google OAuth must not restore session after logout',
    () async {
      bloc.add(GoogleLoginSubmitted());

      await repository.googleStarted.future.timeout(timeout);

      expect(bloc.state, isA<AuthLoading>());

      final signedOut = bloc.stream
          .firstWhere((state) => state is AuthInitial)
          .timeout(timeout);

      bloc.add(LogoutRequested());

      await signedOut;

      expect(repository.logoutCalls, 1);

      // Google SDK возвращает результат после logout.
      repository.googleResponse.complete();

      await pumpEventQueue();

      expect(
        bloc.state,
        isA<AuthInitial>(),
        reason: 'Delayed Google OAuth restored a closed session',
      );
    },
  );

  // ==========================================================
  // 4. DELAYED SESSION CHECK AFTER LOGOUT
  // ==========================================================

  test(
    'Stale token check must not authenticate after logout',
    () async {
      bloc.add(CheckAuthStatus());

      await repository.checkStarted.future.timeout(timeout);

      bloc.add(LogoutRequested());

      await repository.logoutCompleted.future.timeout(timeout);

      await pumpEventQueue();

      expect(bloc.state, isA<AuthInitial>());

      // Возвращается устаревший результат проверки токена.
      repository.checkResponse.complete(true);

      await pumpEventQueue();

      expect(
        bloc.state,
        isA<AuthInitial>(),
        reason: 'Stale token check restored a closed session',
      );
    },
  );
}
