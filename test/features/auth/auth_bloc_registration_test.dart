import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/auth/data/repositories/auth_repository.dart';
import 'package:findway_mobile/features/auth/presentation/bloc/auth_bloc.dart';

// ============================================================
// FINDWAY — REGISTRATION REPOSITORY FAKE
// ============================================================

class RegistrationRepository extends Fake implements AuthRepository {
  Object? registrationError;

  int registrationCalls = 0;

  String? lastUsername;
  String? lastEmail;
  String? lastPassword;
  String? lastPasswordConfirmation;
  bool? lastTermsAccepted;

  String responseKey = AuthRepository.registrationPendingKey;

  @override
  Future<String> register(
    String username,
    String email,
    String password,
    String passwordConfirmation,
    bool termsAccepted,
  ) async {
    registrationCalls++;

    lastUsername = username;
    lastEmail = email;
    lastPassword = password;
    lastPasswordConfirmation = passwordConfirmation;
    lastTermsAccepted = termsAccepted;

    if (registrationError != null) {
      throw registrationError!;
    }

    return responseKey;
  }
}

// ============================================================
// REGISTRATION TEST SUITE
// ============================================================

void main() {
  late RegistrationRepository repository;
  late AuthBloc bloc;

  setUp(() {
    repository = RegistrationRepository();

    bloc = AuthBloc(repository: repository);
  });

  tearDown(() async {
    await bloc.close();
  });

  // ==========================================================
  // Вспомогательный метод запуска регистрации.
  // ==========================================================

  Future<List<AuthState>> performRegistration({
    bool termsAccepted = true,
    String confirmation = 'test-password',
  }) async {
    final states = <AuthState>[];

    final subscription = bloc.stream.listen(states.add);

    final completed = bloc.stream
        .firstWhere(
          (state) =>
              state is AuthRegistrationSuccess ||
              state is AuthError ||
              state is AuthAuthenticated,
        )
        .timeout(const Duration(seconds: 3));

    try {
      bloc.add(
        RegisterSubmitted(
          username: 'TestUser',
          email: 'user@example.test',
          password: 'test-password',
          passwordConfirmation: confirmation,
          termsAccepted: termsAccepted,
        ),
      );

      await completed;

      return states;
    } finally {
      await subscription.cancel();
    }
  }

  // ==========================================================
  // 1. SUCCESSFUL REGISTRATION
  // ==========================================================

  group('AuthBloc — successful registration', () {
    test('Registration emits Loading and Success', () async {
      final states = await performRegistration();

      expect(
        states,
        [
          AuthLoading(),
          const AuthRegistrationSuccess(
            AuthRepository.registrationPendingKey,
          ),
        ],
      );
    });

    test('Registration does not authenticate automatically', () async {
      final states = await performRegistration();

      expect(bloc.state, isA<AuthRegistrationSuccess>());

      expect(
        states.whereType<AuthAuthenticated>(),
        isEmpty,
      );
    });

    test('Registration invokes repository exactly once', () async {
      await performRegistration();

      expect(repository.registrationCalls, 1);
    });

    test('All registration fields are forwarded correctly', () async {
      await performRegistration();

      expect(repository.lastUsername, 'TestUser');
      expect(repository.lastEmail, 'user@example.test');
      expect(repository.lastPassword, 'test-password');

      expect(
        repository.lastPasswordConfirmation,
        'test-password',
      );

      expect(repository.lastTermsAccepted, isTrue);
    });

    test('Server confirmation message is preserved', () async {
      repository.responseKey = 'auth.registration.confirm_email';

      await performRegistration();

      final state = bloc.state as AuthRegistrationSuccess;

      expect(
        state.message,
        'auth.registration.confirm_email',
      );
    });
  });

  // ==========================================================
  // 2. TERMS AND PASSWORD CONFIRMATION
  // ==========================================================

  group('AuthBloc — registration contract', () {
    test('Terms rejection is forwarded without modification', () async {
      repository.registrationError = Exception(
        AuthRepository.registrationInvalidKey,
      );

      await performRegistration(termsAccepted: false);

      expect(repository.lastTermsAccepted, isFalse);

      expect(
        bloc.state,
        const AuthError(
          AuthRepository.registrationInvalidKey,
        ),
      );
    });

    test('Password confirmation is forwarded independently', () async {
      repository.registrationError = Exception(
        AuthRepository.registrationInvalidKey,
      );

      await performRegistration(
        confirmation: 'different-password',
      );

      expect(
        repository.lastPasswordConfirmation,
        'different-password',
      );

      expect(bloc.state, isA<AuthError>());
    });
  });

  // ==========================================================
  // 3. ERROR MAPPING
  // ==========================================================

  group('AuthBloc — registration errors', () {
    final errorKeys = <String>[
      AuthRepository.registrationInvalidKey,
      AuthRepository.networkErrorKey,
      AuthRepository.serverErrorKey,
    ];

    for (final key in errorKeys) {
      test('Preserves registration error key: $key', () async {
        repository.registrationError = Exception(key);

        final states = await performRegistration();

        expect(
          states,
          [
            AuthLoading(),
            AuthError(key),
          ],
        );
      });
    }

    test('Unknown registration error maps to server error', () async {
      repository.registrationError = Exception(
        'Unexpected registration failure',
      );

      await performRegistration();

      expect(
        bloc.state,
        const AuthError(AuthRepository.serverErrorKey),
      );
    });
  });

  // ==========================================================
  // 4. REGISTRATION RECOVERY
  // ==========================================================

  group('AuthBloc — registration recovery', () {
    test('Successful retry after registration failure', () async {
      repository.registrationError = Exception(
        AuthRepository.registrationInvalidKey,
      );

      await performRegistration();

      expect(bloc.state, isA<AuthError>());

      repository.registrationError = null;

      final states = await performRegistration();

      expect(
        states,
        [
          AuthLoading(),
          const AuthRegistrationSuccess(
            AuthRepository.registrationPendingKey,
          ),
        ],
      );

      expect(repository.registrationCalls, 2);
    });
  });
}
