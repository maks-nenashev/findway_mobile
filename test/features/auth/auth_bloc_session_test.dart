import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/auth/data/repositories/auth_repository.dart';
import 'package:findway_mobile/features/auth/presentation/bloc/auth_bloc.dart';

// ============================================================
// FINDWAY — SESSION LIFECYCLE REPOSITORY
// ============================================================

class SessionRepository extends Fake implements AuthRepository {
  bool validToken = false;

  int tokenChecks = 0;
  int logoutCalls = 0;
  int clearTokenCalls = 0;

  Object? logoutError;

  Completer<void>? pendingLogout;

  Completer<void>? checkCompleted;
  Completer<void>? clearCompleted;
  Completer<void>? logoutStarted;

  @override
  Future<bool> hasValidToken() async {
    tokenChecks++;

    final signal = checkCompleted;

    if (signal != null && !signal.isCompleted) {
      signal.complete();
    }

    return validToken;
  }

  @override
  Future<void> clearToken() async {
    clearTokenCalls++;
    validToken = false;

    final signal = clearCompleted;

    if (signal != null && !signal.isCompleted) {
      signal.complete();
    }
  }

  @override
  Future<void> logout() async {
    logoutCalls++;

    final signal = logoutStarted;

    if (signal != null && !signal.isCompleted) {
      signal.complete();
    }

    try {
      if (pendingLogout != null) {
        await pendingLogout!.future;
      }

      if (logoutError != null) {
        throw logoutError!;
      }
    } finally {
      await clearToken();
    }
  }
}

// ============================================================
// SESSION LIFECYCLE TEST SUITE
// ============================================================

void main() {
  late SessionRepository repository;
  late AuthBloc bloc;

  const timeout = Duration(seconds: 3);

  setUp(() {
    repository = SessionRepository();

    bloc = AuthBloc(repository: repository);
  });

  tearDown(() async {
    final pending = repository.pendingLogout;

    if (pending != null && !pending.isCompleted) {
      pending.complete();
    }

    await bloc.close();
  });

  // Подготовка авторизованной сессии.

  Future<void> authenticate() async {
    repository.validToken = true;

    final authenticated = bloc.stream
        .firstWhere((state) => state is AuthAuthenticated)
        .timeout(timeout);

    bloc.add(CheckAuthStatus());

    await authenticated;

    expect(bloc.state, isA<AuthAuthenticated>());
  }

  Future<void> dispatchAndWaitForLogout(
    AuthEvent event,
  ) async {
    final signedOut = bloc.stream
        .firstWhere((state) => state is AuthInitial)
        .timeout(timeout);

    bloc.add(event);

    await signedOut;
  }

  // ==========================================================
  // 1. SESSION RESTORATION
  // ==========================================================

  group('AuthBloc — session restoration', () {
    test('Application starts in AuthInitial', () {
      expect(bloc.state, isA<AuthInitial>());
      expect(repository.tokenChecks, 0);
    });

    test('Stored token restores authenticated session', () async {
      await authenticate();

      expect(repository.tokenChecks, 1);
      expect(repository.validToken, isTrue);
    });

    test('Missing token keeps unauthenticated state', () async {
      repository.validToken = false;
      repository.checkCompleted = Completer<void>();

      bloc.add(CheckAuthStatus());

      await repository.checkCompleted!.future.timeout(timeout);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state, isA<AuthInitial>());
      expect(repository.tokenChecks, 1);
    });

    test('Session restoration does not clear stored token', () async {
      await authenticate();

      expect(repository.clearTokenCalls, 0);
      expect(repository.logoutCalls, 0);
      expect(repository.validToken, isTrue);
    });

    test('Repeated session check preserves authentication', () async {
      await authenticate();

      repository.checkCompleted = Completer<void>();

      bloc.add(CheckAuthStatus());

      await repository.checkCompleted!.future.timeout(timeout);
      await Future<void>.delayed(Duration.zero);

      expect(repository.tokenChecks, 2);
      expect(bloc.state, isA<AuthAuthenticated>());
      expect(repository.clearTokenCalls, 0);
    });

    test('Removed token invalidates restored session', () async {
      await authenticate();

      repository.validToken = false;

      await dispatchAndWaitForLogout(CheckAuthStatus());

      expect(bloc.state, isA<AuthInitial>());
      expect(repository.tokenChecks, 2);
    });
  });

  // ==========================================================
  // 2. EXPLICIT LOGOUT
  // ==========================================================

  group('AuthBloc — explicit logout', () {
    test('Logout returns to AuthInitial', () async {
      await authenticate();

      await dispatchAndWaitForLogout(LogoutRequested());

      expect(bloc.state, isA<AuthInitial>());
      expect(repository.logoutCalls, 1);
    });

    test('Logout delegates token cleanup to repository', () async {
      await authenticate();

      await dispatchAndWaitForLogout(LogoutRequested());

      expect(repository.validToken, isFalse);
      expect(repository.clearTokenCalls, 1);
    });

    test('Logout succeeds locally after repository failure', () async {
      await authenticate();

      repository.logoutError = Exception(
        'Simulated network failure',
      );

      await dispatchAndWaitForLogout(LogoutRequested());

      expect(bloc.state, isA<AuthInitial>());
      expect(repository.logoutCalls, 1);
      expect(repository.validToken, isFalse);
    });

    test('Logout waits for repository completion', () async {
      await authenticate();

      repository.pendingLogout = Completer<void>();
      repository.logoutStarted = Completer<void>();

      final signedOut = bloc.stream
          .firstWhere((state) => state is AuthInitial)
          .timeout(timeout);

      bloc.add(LogoutRequested());

      await repository.logoutStarted!.future.timeout(timeout);

      expect(repository.logoutCalls, 1);
      expect(bloc.state, isA<AuthAuthenticated>());

      repository.pendingLogout!.complete();

      await signedOut;

      expect(bloc.state, isA<AuthInitial>());
      expect(repository.validToken, isFalse);
    });

    test('Logout prevents session restoration', () async {
      await authenticate();

      await dispatchAndWaitForLogout(LogoutRequested());

      repository.checkCompleted = Completer<void>();

      bloc.add(CheckAuthStatus());

      await repository.checkCompleted!.future.timeout(timeout);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state, isA<AuthInitial>());
      expect(repository.validToken, isFalse);
    });
  });

  // ==========================================================
  // 3. SERVER SESSION EXPIRATION
  // ==========================================================

  group('AuthBloc — session expiration', () {
    test('Expired session returns to AuthInitial', () async {
      await authenticate();

      await dispatchAndWaitForLogout(SessionExpired());

      expect(bloc.state, isA<AuthInitial>());
    });

    test('Session expiration clears token', () async {
      await authenticate();

      await dispatchAndWaitForLogout(SessionExpired());

      expect(repository.clearTokenCalls, 1);
      expect(repository.validToken, isFalse);
    });

    test('Session expiration avoids remote logout', () async {
      await authenticate();

      await dispatchAndWaitForLogout(SessionExpired());

      expect(repository.logoutCalls, 0);
    });

    test('Repeated expiration keeps unauthenticated state', () async {
      await authenticate();

      await dispatchAndWaitForLogout(SessionExpired());

      repository.clearCompleted = Completer<void>();

      bloc.add(SessionExpired());

      await repository.clearCompleted!.future.timeout(timeout);
      await Future<void>.delayed(Duration.zero);

      expect(bloc.state, isA<AuthInitial>());
      expect(repository.validToken, isFalse);
      expect(repository.logoutCalls, 0);
    });

    test('New session can be restored after expiration', () async {
      await authenticate();

      await dispatchAndWaitForLogout(SessionExpired());

      await authenticate();

      expect(bloc.state, isA<AuthAuthenticated>());
      expect(repository.tokenChecks, 2);
      expect(repository.clearTokenCalls, 1);
    });
  });
}
