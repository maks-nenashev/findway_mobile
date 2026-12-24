// =============================================================================
// FILE: lib/features/auth/presentation/bloc/auth_bloc.dart
// PURPOSE: Authentication state transitions; messages remain stable keys.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:findway_mobile/features/auth/data/repositories/auth_repository.dart';

abstract class AuthEvent extends Equatable {
  const AuthEvent();

  @override
  List<Object?> get props => [];
}

class CheckAuthStatus extends AuthEvent {}

class LoginSubmitted extends AuthEvent {
  final String email;
  final String password;

  const LoginSubmitted(this.email, this.password);

  @override
  List<Object?> get props => [email, password];
}

class RegisterSubmitted extends AuthEvent {
  final String username;
  final String email;
  final String password;
  final String passwordConfirmation;
  final bool termsAccepted;

  const RegisterSubmitted({
    required this.username,
    required this.email,
    required this.password,
    required this.passwordConfirmation,
    required this.termsAccepted,
  });

  @override
  List<Object?> get props => [
        username,
        email,
        password,
        passwordConfirmation,
        termsAccepted,
      ];
}

class GoogleLoginSubmitted extends AuthEvent {}

class LogoutRequested extends AuthEvent {}

class SessionExpired extends AuthEvent {
  final String? expectedToken;

  const SessionExpired({this.expectedToken});
}

abstract class AuthState extends Equatable {
  const AuthState();

  @override
  List<Object?> get props => [];
}

class AuthInitial extends AuthState {}

class AuthLoading extends AuthState {}

class AuthAuthenticated extends AuthState {}

class AuthRegistrationSuccess extends AuthState {
  /// Stable translation key, not a localized server sentence.
  final String message;

  const AuthRegistrationSuccess(this.message);

  @override
  List<Object?> get props => [message];
}

class AuthError extends AuthState {
  /// Stable translation key, not a localized server sentence.
  final String message;

  const AuthError(this.message);

  @override
  List<Object?> get props => [message];
}

class AuthBloc extends Bloc<AuthEvent, AuthState> {
  final AuthRepository repository;

  // Generation of the current authentication session.
  int _sessionEpoch = 0;

  // Number of active session termination operations.
  int _ending = 0;

  AuthBloc({required this.repository}) : super(AuthInitial()) {
    on<CheckAuthStatus>((event, emit) async {
      if (_ending > 0) return;

      final epoch = _sessionEpoch;
      final hasToken = await repository.hasValidToken();
      if (epoch != _sessionEpoch || emit.isDone) return;

      if (hasToken) {
        emit(AuthAuthenticated());
      } else {
        emit(AuthInitial());
      }
    });

    on<LoginSubmitted>((event, emit) async {
      if (_ending > 0) return;

      final epoch = _sessionEpoch;
      emit(AuthLoading());
      try {
        await repository.login(event.email, event.password);
        if (epoch != _sessionEpoch || emit.isDone) return;

        emit(AuthAuthenticated());
      } catch (e) {
        if (epoch != _sessionEpoch || emit.isDone) return;
        emit(AuthError(_messageKey(e)));
      }
    });

    on<RegisterSubmitted>((event, emit) async {
      if (_ending > 0) return;

      final epoch = _sessionEpoch;
      emit(AuthLoading());
      try {
        final messageKey = await repository.register(
          event.username,
          event.email,
          event.password,
          event.passwordConfirmation,
          event.termsAccepted,
        );
        if (epoch != _sessionEpoch || emit.isDone) return;

        debugPrint('[AuthBloc] Registration succeeded: $messageKey');
        emit(AuthRegistrationSuccess(messageKey));
      } catch (e) {
        if (epoch != _sessionEpoch || emit.isDone) return;
        emit(AuthError(_messageKey(e)));
      }
    });

    on<GoogleLoginSubmitted>((event, emit) async {
      if (_ending > 0) return;

      final epoch = _sessionEpoch;
      emit(AuthLoading());
      try {
        await repository.loginWithGoogle();
        if (epoch != _sessionEpoch || emit.isDone) return;

        emit(AuthAuthenticated());
      } catch (e) {
        if (epoch != _sessionEpoch || emit.isDone) return;
        emit(AuthError(_messageKey(e)));
      }
    });

    on<LogoutRequested>((event, emit) async {
      _sessionEpoch++;
      _ending++;
      try {
        await repository.logout();
      } catch (_) {
        // Ignore network errors; local token is already cleared in finally.
      } finally {
        _ending--;
        emit(AuthInitial());
      }
    });

    on<SessionExpired>((event, emit) async {
      _ending++;

      try {
        final expectedToken = event.expectedToken;

        if (expectedToken != null) {
          final cleared = await repository.clearTokenIfMatches(
            expectedToken,
          );

          // An obsolete expiration event must not
          // invalidate the active authentication session.
          if (!cleared) return;

          _sessionEpoch++;
        } else {
          // Explicit expiration retains the existing contract.
          _sessionEpoch++;
          await repository.clearToken();
        }
      } finally {
        _ending--;
      }

      if (!emit.isDone && state is! AuthInitial) {
        emit(AuthInitial());
      }
    });
  }

  String _messageKey(Object error) {
    final message = error.toString().replaceFirst('Exception: ', '').trim();

    // Do not expose raw exception wrappers to the UI.
    if (message.startsWith('devise.') ||
        message.startsWith('errors.') ||
        message.startsWith('auth.')) {
      return message;
    }

    debugPrint('[AuthBloc] Unmapped authentication error: $message');
    return AuthRepository.serverErrorKey;
  }
}
