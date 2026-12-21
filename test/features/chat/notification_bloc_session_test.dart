import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/auth/data/repositories/auth_repository.dart';
import 'package:findway_mobile/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:findway_mobile/features/chat/presentation/bloc/notification_bloc.dart';

import 'notification_bloc_test.dart'
    show ManualPeriodicTimer, FakeNotificationRepository, flush;

// ============================================================
// CONTROLLED AUTHENTICATION REPOSITORY
// ============================================================

class FakeSessionRepository extends Fake implements AuthRepository {
  bool hasToken = false;

  @override
  Future<bool> hasValidToken() async {
    return hasToken;
  }

  @override
  Future<void> logout() async {
    hasToken = false;
  }

  @override
  Future<void> clearToken() async {
    hasToken = false;
  }
}

// ============================================================
// INTEGRATION TESTS
// ============================================================

void main() {
  late FakeSessionRepository authRepository;
  late FakeNotificationRepository repository;

  late AuthBloc authBloc;
  late NotificationBloc notificationBloc;

  late List<ManualPeriodicTimer> timers;

  setUp(() {
    authRepository = FakeSessionRepository();

    repository = FakeNotificationRepository();

    authBloc = AuthBloc(
      repository: authRepository,
    );

    timers = [];
  });

  void createNotificationBloc() {
    notificationBloc = runZoned(
      () => NotificationBloc(
        repository: repository,
        authBloc: authBloc,
      ),
      zoneSpecification: ZoneSpecification(
        createPeriodicTimer: (
          self,
          parent,
          zone,
          duration,
          callback,
        ) {
          final timer = ManualPeriodicTimer(
            duration,
            (timer) => zone.runUnary(callback, timer),
          );

          timers.add(timer);

          return timer;
        },
      ),
    );

    addTearDown(() async {
      for (final request in repository.pending) {
        if (!request.isCompleted) {
          request.complete(0);
        }
      }

      await flush();

      if (!notificationBloc.isClosed) {
        await notificationBloc.close();
      }

      if (!authBloc.isClosed) {
        await authBloc.close();
      }
    });
  }

  Future<void> authenticate() async {
    authRepository.hasToken = true;

    authBloc.add(CheckAuthStatus());

    await flush();

    expect(authBloc.state, isA<AuthAuthenticated>());
  }

  Future<void> logout() async {
    authBloc.add(LogoutRequested());

    await flush();

    expect(authBloc.state, isA<AuthInitial>());
  }

  // ==========================================================
  // GUEST SESSION
  // ==========================================================

  test('Guest session starts without notification polling', () async {
    createNotificationBloc();

    await flush();

    expect(repository.calls, 0);
    expect(timers, isEmpty);
    expect(notificationBloc.state, 0);
  });

  test('Guest session cannot manually request unread count', () async {
    createNotificationBloc();

    notificationBloc.add(CheckUnread());

    await flush();

    expect(repository.calls, 0);
    expect(notificationBloc.state, 0);
  });

  // ==========================================================
  // AUTHENTICATION
  // ==========================================================

  test('Authentication starts notification polling', () async {
    createNotificationBloc();

    await authenticate();

    expect(repository.calls, 1);
    expect(timers, hasLength(1));
    expect(timers.single.isActive, isTrue);
    expect(notificationBloc.state, 7);
  });

  test('Already authenticated session starts correctly', () async {
    await authenticate();

    createNotificationBloc();

    await flush();

    expect(repository.calls, 1);
    expect(timers, hasLength(1));
    expect(notificationBloc.state, 7);
  });

  test('Repeated authentication check cannot duplicate timer', () async {
    createNotificationBloc();

    await authenticate();
    await authenticate();

    expect(timers, hasLength(1));
    expect(repository.calls, 1);
  });

  // ==========================================================
  // SESSION TERMINATION
  // ==========================================================

  test('Logout stops timer and clears unread counter', () async {
    createNotificationBloc();

    await authenticate();

    expect(notificationBloc.state, 7);

    await logout();

    expect(notificationBloc.state, 0);
    expect(timers.single.isActive, isFalse);

    await timers.single.advance(
      const Duration(seconds: 120),
    );

    expect(repository.calls, 1);
  });

  test('Session expiration stops notification polling', () async {
    createNotificationBloc();

    await authenticate();

    authBloc.add(SessionExpired());

    await flush();

    expect(authBloc.state, isA<AuthInitial>());
    expect(notificationBloc.state, 0);
    expect(timers.single.isActive, isFalse);
  });

  // ==========================================================
  // CROSS-SESSION REQUEST ISOLATION
  // ==========================================================

  test('Previous session cannot overwrite new user counter', () async {
    createNotificationBloc();

    repository.delayNext = true;

    await authenticate();

    expect(repository.pending, hasLength(1));
    expect(repository.calls, 1);

    final oldRequest = repository.pending.single;

    await logout();

    expect(notificationBloc.state, 0);

    repository.count = 15;

    await authenticate();

    expect(repository.calls, 2);
    expect(notificationBloc.state, 15);

    expect(timers, hasLength(2));
    expect(timers.first.isActive, isFalse);
    expect(timers.last.isActive, isTrue);

    // Delayed HTTP response from the previous session.
    oldRequest.complete(999);

    await flush();

    expect(
      notificationBloc.state,
      15,
      reason: 'Previous session corrupted active counter',
    );
  });
}
