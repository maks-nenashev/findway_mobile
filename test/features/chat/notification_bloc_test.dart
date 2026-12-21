import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/chat/data/repositories/chat_repository.dart';
import 'package:findway_mobile/features/chat/presentation/bloc/notification_bloc.dart';

// ============================================================
// CONTROLLED PERIODIC TIMER
// ============================================================

class ManualPeriodicTimer implements Timer {
  final Duration interval;
  final void Function(Timer) callback;

  bool _active = true;
  int _tick = 0;
  int _elapsed = 0;

  ManualPeriodicTimer(this.interval, this.callback);

  @override
  bool get isActive => _active;

  @override
  int get tick => _tick;

  @override
  void cancel() {
    _active = false;
  }

  Future<void> advance(Duration duration) async {
    if (!_active) return;

    _elapsed += duration.inMicroseconds;

    while (_active && _elapsed >= interval.inMicroseconds) {
      _elapsed -= interval.inMicroseconds;

      _tick++;

      callback(this);

      await flush();
    }
  }
}

Future<void> flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

// ============================================================
// FAKE REPOSITORY
// ============================================================

class FakeNotificationRepository extends Fake implements ChatRepository {
  int calls = 0;
  int count = 7;

  bool fail = false;
  bool delayNext = false;

  final pending = <Completer<int>>[];

  @override
  Future<int> getTotalUnreadCount() async {
    calls++;

    if (delayNext) {
      delayNext = false;

      final completer = Completer<int>();

      pending.add(completer);

      return completer.future;
    }

    if (fail) {
      throw Exception('Notification network failure');
    }

    return count;
  }
}

// ============================================================
// REAL ASYNC EXECUTION WITH MANUAL PERIODIC TIMER
// ============================================================

void notificationTest(
  String name,
  Future<void> Function(
    ManualPeriodicTimer timer,
    FakeNotificationRepository repository,
    NotificationBloc bloc,
  ) body,
) {
  test(name, () async {
    final repository = FakeNotificationRepository();

    late ManualPeriodicTimer timer;

    final bloc = runZoned(
      () => NotificationBloc(repository: repository),
      zoneSpecification: ZoneSpecification(
        createPeriodicTimer: (
          self,
          parent,
          zone,
          duration,
          callback,
        ) {
          timer = ManualPeriodicTimer(
            duration,
            (timer) => zone.runUnary(callback, timer),
          );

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

      if (!bloc.isClosed) {
        await bloc.close().timeout(
              const Duration(seconds: 3),
            );
      }

      expect(timer.isActive, isFalse);
    });

    await body(timer, repository, bloc);
  });
}

// ============================================================
// TEST SUITE
// ============================================================

void main() {
  group('NotificationBloc — initialization', () {
    notificationTest(
      'Initial state automatically loads unread counter',
      (timer, repository, bloc) async {
        expect(bloc.state, 0);

        await flush();

        expect(repository.calls, 1);
        expect(bloc.state, 7);
      },
    );

    notificationTest(
      'Manual refresh updates unread counter',
      (timer, repository, bloc) async {
        await flush();

        repository.count = 15;

        bloc.add(CheckUnread());

        await flush();

        expect(repository.calls, 2);
        expect(bloc.state, 15);
      },
    );
  });

  // ==========================================================
  // PERIODIC POLLING
  // ==========================================================

  group('NotificationBloc — polling', () {
    notificationTest(
      'Periodic refresh executes every 30 seconds',
      (timer, repository, bloc) async {
        await flush();

        expect(
          timer.interval,
          const Duration(seconds: 30),
        );

        expect(repository.calls, 1);

        repository.count = 12;

        await timer.advance(
          const Duration(seconds: 29),
        );

        expect(repository.calls, 1);

        await timer.advance(
          const Duration(seconds: 1),
        );

        expect(repository.calls, 2);
        expect(bloc.state, 12);

        repository.count = 20;

        await timer.advance(
          const Duration(seconds: 30),
        );

        expect(repository.calls, 3);
        expect(bloc.state, 20);
      },
    );
  });

  // ==========================================================
  // ERROR HANDLING
  // ==========================================================

  group('NotificationBloc — error handling', () {
    notificationTest(
      'Network failure preserves existing zero fallback',
      (timer, repository, bloc) async {
        await flush();

        expect(bloc.state, 7);

        repository.fail = true;

        bloc.add(CheckUnread());

        await flush();

        expect(bloc.state, 0);
      },
    );

    notificationTest(
      'Polling recovers after temporary failure',
      (timer, repository, bloc) async {
        await flush();

        repository.fail = true;

        bloc.add(CheckUnread());

        await flush();

        expect(bloc.state, 0);

        repository.fail = false;
        repository.count = 19;

        await timer.advance(
          const Duration(seconds: 30),
        );

        expect(bloc.state, 19);
      },
    );

    notificationTest(
      'Negative unread count must not reach UI',
      (timer, repository, bloc) async {
        await flush();

        repository.count = -5;

        bloc.add(CheckUnread());

        await flush();

        expect(bloc.state, 0);
      },
    );
  });

  // ==========================================================
  // CONCURRENT POLLING
  // ==========================================================

  group('NotificationBloc — concurrency', () {
    notificationTest(
      'Pending refresh prevents duplicate manual requests',
      (timer, repository, bloc) async {
        await flush();

        repository.delayNext = true;

        bloc.add(CheckUnread());

        await flush();

        expect(repository.calls, 2);
        expect(repository.pending, hasLength(1));

        bloc.add(CheckUnread());
        bloc.add(CheckUnread());

        await flush();

        expect(
          repository.calls,
          2,
          reason: 'Unread polling requests overlapped',
        );

        repository.pending.single.complete(25);

        await flush();

        expect(bloc.state, 25);
      },
    );

    notificationTest(
      'Timer cannot overlap pending network request',
      (timer, repository, bloc) async {
        await flush();

        repository.delayNext = true;

        bloc.add(CheckUnread());

        await flush();

        expect(repository.calls, 2);

        await timer.advance(
          const Duration(seconds: 30),
        );

        expect(
          repository.calls,
          2,
          reason: 'Timer started overlapping HTTP request',
        );

        repository.pending.single.complete(30);

        await flush();

        expect(bloc.state, 30);

        repository.count = 31;

        await timer.advance(
          const Duration(seconds: 30),
        );

        expect(repository.calls, 3);
        expect(bloc.state, 31);
      },
    );
  });

  // ==========================================================
  // RESOURCE LIFECYCLE
  // ==========================================================

  group('NotificationBloc — lifecycle', () {
    notificationTest(
      'Closing bloc stops periodic polling',
      (timer, repository, bloc) async {
        await flush();

        expect(repository.calls, 1);
        expect(timer.isActive, isTrue);

        await bloc.close().timeout(
              const Duration(seconds: 3),
            );

        await timer.advance(
          const Duration(seconds: 120),
        );

        expect(timer.isActive, isFalse);
        expect(bloc.isClosed, isTrue);
        expect(repository.calls, 1);
      },
    );

    notificationTest(
      'Late response cannot update closed bloc',
      (timer, repository, bloc) async {
        await flush();

        repository.delayNext = true;

        bloc.add(CheckUnread());

        await flush();

        expect(repository.pending, hasLength(1));

        final previousCount = bloc.state;

        final closing = bloc.close();

        await flush();

        repository.pending.single.complete(999);

        await closing.timeout(
          const Duration(seconds: 3),
        );

        expect(bloc.isClosed, isTrue);
        expect(bloc.state, previousCount);

        await timer.advance(
          const Duration(seconds: 120),
        );

        expect(timer.isActive, isFalse);
        expect(repository.calls, 2);
      },
    );
  });
}
