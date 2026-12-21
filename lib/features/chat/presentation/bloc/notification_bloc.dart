import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:findway_mobile/features/auth/presentation/bloc/auth_bloc.dart';

import '../../data/repositories/chat_repository.dart';

// Notification events.

abstract class NotificationEvent {}

class CheckUnread extends NotificationEvent {}

class _ResetUnread extends NotificationEvent {
  final int epoch;

  _ResetUnread(this.epoch);
}

// Session-aware notification polling.

class NotificationBloc extends Bloc<NotificationEvent, int> {
  final ChatRepository repository;

  static const Duration _pollingInterval = Duration(seconds: 30);

  Timer? _timer;
  StreamSubscription<AuthState>? _authSubscription;

  bool _pollingEnabled = false;
  bool _closing = false;

  int _sessionEpoch = 0;
  int? _activeRequestEpoch;

  NotificationBloc({
    required this.repository,
    AuthBloc? authBloc,
  }) : super(0) {
    on<CheckUnread>(_onCheckUnread);

    on<_ResetUnread>((event, emit) {
      if (!_closing && event.epoch == _sessionEpoch) {
        emit(0);
      }
    });

    if (authBloc == null) {
      _setPollingEnabled(true);
    } else {
      _authSubscription = authBloc.stream.listen(
        _onAuthState,
      );

      _onAuthState(authBloc.state);
    }
  }

  // Authentication lifecycle.

  void _onAuthState(AuthState state) {
    _setPollingEnabled(state is AuthAuthenticated);
  }

  void _setPollingEnabled(bool enabled) {
    if (_closing || isClosed) return;
    if (_pollingEnabled == enabled) return;

    _pollingEnabled = enabled;
    _sessionEpoch++;
    _activeRequestEpoch = null;

    _timer?.cancel();
    _timer = null;

    add(_ResetUnread(_sessionEpoch));

    if (!enabled) return;

    _timer = Timer.periodic(
      _pollingInterval,
      (_) {
        if (_pollingEnabled && !_closing && !isClosed) {
          add(CheckUnread());
        }
      },
    );

    add(CheckUnread());
  }

  // Single-flight polling with session isolation.

  Future<void> _onCheckUnread(
    CheckUnread event,
    Emitter<int> emit,
  ) async {
    if (!_pollingEnabled || _closing || isClosed) {
      return;
    }

    final epoch = _sessionEpoch;

    if (_activeRequestEpoch == epoch) return;

    _activeRequestEpoch = epoch;

    try {
      final count = await repository.getTotalUnreadCount();

      if (_closing ||
          isClosed ||
          !_pollingEnabled ||
          epoch != _sessionEpoch ||
          emit.isDone) {
        return;
      }

      emit(count < 0 ? 0 : count);
    } catch (_) {
      if (_closing ||
          isClosed ||
          !_pollingEnabled ||
          epoch != _sessionEpoch ||
          emit.isDone) {
        return;
      }

      emit(0);
    } finally {
      if (_activeRequestEpoch == epoch) {
        _activeRequestEpoch = null;
      }
    }
  }

  // Resource cleanup.

  @override
  Future<void> close() async {
    _closing = true;
    _pollingEnabled = false;
    _sessionEpoch++;

    _timer?.cancel();
    _timer = null;

    await _authSubscription?.cancel();
    _authSubscription = null;

    await super.close();
  }
}
