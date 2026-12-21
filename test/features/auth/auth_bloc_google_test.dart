import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/auth/data/repositories/auth_repository.dart';
import 'package:findway_mobile/features/auth/presentation/bloc/auth_bloc.dart';

// ============================================================
// FINDWAY — GOOGLE AUTHENTICATION REPOSITORY FAKE
// ============================================================

class GoogleAuthRepository extends Fake implements AuthRepository {
  Object? googleError;

  int googleLoginCalls = 0;

  Completer<void>? pendingLogin;

  @override
  Future<void> loginWithGoogle() async {
    googleLoginCalls++;

    if (pendingLogin != null) {
      await pendingLogin!.future;
    }

    if (googleError != null) {
      throw googleError!;
    }
  }
}

// ============================================================
// GOOGLE AUTHENTICATION TEST SUITE
// ============================================================

void main() {
  late GoogleAuthRepository repository;
  late AuthBloc bloc;

  setUp(() {
    repository = GoogleAuthRepository();

    bloc = AuthBloc(repository: repository);
  });

  tearDown(() async {
    final pending = repository.pendingLogin;

    if (pending != null && !pending.isCompleted) {
      pending.complete();
    }

    await bloc.close();
  });

  // ==========================================================
  // Вспомогательный метод запуска Google OAuth.
  // ==========================================================

  Future<List<AuthState>> performGoogleLogin() async {
    final states =
        bloc.stream.take(2).toList().timeout(const Duration(seconds: 3));

    bloc.add(GoogleLoginSubmitted());

    return states;
  }

  // ==========================================================
  // 1. SUCCESSFUL GOOGLE AUTHENTICATION
  // ==========================================================

  group('AuthBloc — Google login success', () {
    test('Google login emits Loading and Authenticated', () async {
      final states = await performGoogleLogin();

      expect(
        states,
        [
          AuthLoading(),
          AuthAuthenticated(),
        ],
      );

      expect(bloc.state, isA<AuthAuthenticated>());
    });

    test('Google repository is invoked exactly once', () async {
      await performGoogleLogin();

      expect(repository.googleLoginCalls, 1);
    });

    test('Loading remains active while Google login is pending', () async {
      repository.pendingLogin = Completer<void>();

      final loading = bloc.stream
          .firstWhere((state) => state is AuthLoading)
          .timeout(const Duration(seconds: 3));

      bloc.add(GoogleLoginSubmitted());

      await loading;

      expect(bloc.state, isA<AuthLoading>());
      expect(repository.googleLoginCalls, 1);

      final authenticated = bloc.stream
          .firstWhere((state) => state is AuthAuthenticated)
          .timeout(const Duration(seconds: 3));

      repository.pendingLogin!.complete();

      await authenticated;

      expect(bloc.state, isA<AuthAuthenticated>());
    });
  });

  // ==========================================================
  // 2. GOOGLE OAUTH ERROR CONTRACT
  // ==========================================================

  group('AuthBloc — Google OAuth errors', () {
    final errorKeys = <String>[
      AuthRepository.googleCancelledKey,
      AuthRepository.googleTokenMissingKey,
      AuthRepository.railsTokenMissingKey,
      AuthRepository.invalidCredentialsKey,
      AuthRepository.networkErrorKey,
      AuthRepository.serverErrorKey,
    ];

    for (final key in errorKeys) {
      test('Preserves Google authentication error: $key', () async {
        repository.googleError = Exception(key);

        final states = await performGoogleLogin();

        expect(
          states,
          [
            AuthLoading(),
            AuthError(key),
          ],
        );

        expect(repository.googleLoginCalls, 1);
        expect(bloc.state, isA<AuthError>());
      });
    }
  });

  // ==========================================================
  // 3. UNEXPECTED SDK ERROR
  // ==========================================================

  group('AuthBloc — Google SDK failure handling', () {
    test('Unknown SDK error maps to generic server error', () async {
      repository.googleError = Exception(
        'Unexpected Google SDK failure',
      );

      final states = await performGoogleLogin();

      expect(
        states,
        [
          AuthLoading(),
          const AuthError(AuthRepository.serverErrorKey),
        ],
      );
    });

    test('Internal SDK details are not exposed to UI', () async {
      repository.googleError = StateError(
        'Internal OAuth configuration failure',
      );

      await performGoogleLogin();

      final state = bloc.state as AuthError;

      expect(
        state.message,
        AuthRepository.serverErrorKey,
      );

      expect(
        state.message,
        isNot(contains('configuration')),
      );
    });
  });

  // ==========================================================
  // 4. GOOGLE AUTHENTICATION RECOVERY
  // ==========================================================

  group('AuthBloc — Google login recovery', () {
    test('Successful retry after Google cancellation', () async {
      repository.googleError = Exception(
        AuthRepository.googleCancelledKey,
      );

      await performGoogleLogin();

      expect(
        bloc.state,
        const AuthError(AuthRepository.googleCancelledKey),
      );

      repository.googleError = null;

      final states = await performGoogleLogin();

      expect(
        states,
        [
          AuthLoading(),
          AuthAuthenticated(),
        ],
      );

      expect(repository.googleLoginCalls, 2);
    });

    test('Successful retry after network failure', () async {
      repository.googleError = Exception(
        AuthRepository.networkErrorKey,
      );

      await performGoogleLogin();

      expect(bloc.state, isA<AuthError>());

      repository.googleError = null;

      await performGoogleLogin();

      expect(bloc.state, isA<AuthAuthenticated>());
      expect(repository.googleLoginCalls, 2);
    });
  });
}
