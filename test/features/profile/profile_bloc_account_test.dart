import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/profile/data/models/dashboard_model.dart';
import 'package:findway_mobile/features/profile/data/repositories/profile_repository.dart';
import 'package:findway_mobile/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:findway_mobile/features/profile/presentation/bloc/profile_event.dart';
import 'package:findway_mobile/features/profile/presentation/bloc/profile_state.dart';

// =============================================================================
// ISOLATED ACCOUNT REPOSITORY
// =============================================================================

class FakeAccountRepository extends Fake implements ProfileRepository {
  int fetchCalls = 0;
  int deleteCalls = 0;
  int uploadCalls = 0;
  int resetCalls = 0;

  Object? deleteFailure;

  Completer<void>? pendingDelete;
  Completer<String?>? pendingUpload;
  Completer<DashboardModel>? pendingFetch;

  final activeFetches = <Completer<DashboardModel>>[];

  final dashboard = DashboardModel.fromJson({
    'user': {
      'id': 42,
      'username': 'TestUser',
      'email': 'user@example.com',
      'avatar_url': 'old.jpg',
    },
    'stats': {
      'total_ads': 15,
      'unread_messages': 3,
    },
  });

  @override
  Future<DashboardModel> getDashboard({
    required String locale,
  }) async {
    fetchCalls++;

    final pending = pendingFetch;

    if (pending != null) {
      pendingFetch = null;
      activeFetches.add(pending);

      return pending.future;
    }

    return dashboard;
  }

  @override
  Future<void> deleteAccount() async {
    deleteCalls++;

    final failure = deleteFailure;

    if (failure != null) {
      throw failure;
    }

    if (pendingDelete != null) {
      await pendingDelete!.future;
    }
  }

  @override
  Future<String?> uploadAvatar(String filePath) async {
    uploadCalls++;

    if (pendingUpload != null) {
      return pendingUpload!.future;
    }

    return 'new.jpg';
  }

  @override
  Future<String?> resetAvatar() async {
    resetCalls++;

    return null;
  }
}

// =============================================================================
// ACCOUNT LIFECYCLE REGRESSION TESTS
// =============================================================================

void main() {
  late FakeAccountRepository repository;
  late ProfileBloc bloc;

  const timeout = Duration(seconds: 3);

  setUp(() {
    repository = FakeAccountRepository();

    bloc = ProfileBloc(
      repository: repository,
    );
  });

  tearDown(() async {
    final deletion = repository.pendingDelete;
    final upload = repository.pendingUpload;

    if (deletion != null && !deletion.isCompleted) {
      deletion.complete();
    }

    if (upload != null && !upload.isCompleted) {
      upload.complete('new.jpg');
    }

    final pendingFetch = repository.pendingFetch;

    if (pendingFetch != null && !pendingFetch.isCompleted) {
      pendingFetch.complete(repository.dashboard);
    }

    for (final pending in repository.activeFetches) {
      if (!pending.isCompleted) {
        pending.complete(repository.dashboard);
      }
    }

    await bloc.close();
  });

  Future<void> flush() async {
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }

  Future<ProfileState> load() {
    final completed = bloc.stream
        .firstWhere(
          (state) => state is ProfileLoaded || state is ProfileError,
        )
        .timeout(timeout);

    bloc.add(
      const FetchProfileEvent(locale: 'pl'),
    );

    return completed;
  }

  Future<ProfileState> deleteAccount() {
    final completed = bloc.stream
        .firstWhere(
          (state) =>
              state is ProfileAccountDeleted || state is ProfileDeleteError,
        )
        .timeout(timeout);

    bloc.add(const DeleteAccountRequested());

    return completed;
  }

  // ==========================================================================
  // ACCOUNT DELETE — BASIC CONTRACT
  // ==========================================================================

  group('Account lifecycle — delete contract', () {
    test('Deletion without loaded profile is ignored', () async {
      bloc.add(const DeleteAccountRequested());

      await flush();

      expect(repository.deleteCalls, 0);
      expect(bloc.state, isA<ProfileInitial>());
    });

    test('Successful deletion emits Deleting and AccountDeleted', () async {
      await load();

      final states = bloc.stream.take(2).toList().timeout(timeout);

      bloc.add(const DeleteAccountRequested());

      final result = await states;

      expect(result[0], isA<ProfileDeleting>());
      expect(result[1], isA<ProfileAccountDeleted>());
      expect(repository.deleteCalls, 1);
    });

    test('Failed deletion preserves original dashboard', () async {
      final original = await load() as ProfileLoaded;

      repository.deleteFailure = Exception('Account deletion failed');

      final result = await deleteAccount() as ProfileDeleteError;

      expect(result.message, 'Account deletion failed');

      expect(
        result.dashboard,
        same(original.dashboard),
      );

      expect(result.dashboard.user.id, 42);
    });

    test('Deletion can retry after failure', () async {
      await load();

      repository.deleteFailure = Exception('Temporary error');

      expect(
        await deleteAccount(),
        isA<ProfileDeleteError>(),
      );

      repository.deleteFailure = null;

      expect(
        await deleteAccount(),
        isA<ProfileAccountDeleted>(),
      );

      expect(repository.deleteCalls, 2);
    });
  });

  // ==========================================================================
  // MUTATION GUARDS DURING ACCOUNT DELETION
  // ==========================================================================

  group('Account lifecycle — pending deletion', () {
    test('Pending deletion prevents duplicate request', () async {
      await load();

      repository.pendingDelete = Completer<void>();

      final completed = deleteAccount();

      await flush();

      bloc.add(const DeleteAccountRequested());

      await flush();

      repository.pendingDelete!.complete();

      await completed;
      await flush();

      expect(repository.deleteCalls, 1);
      expect(bloc.state, isA<ProfileAccountDeleted>());
    });

    test('Dashboard fetch is blocked during account deletion', () async {
      await load();

      repository.pendingDelete = Completer<void>();

      final completed = deleteAccount();

      await flush();

      bloc.add(
        const FetchProfileEvent(locale: 'en'),
      );

      await flush();

      final pendingState = bloc.state;

      repository.pendingDelete!.complete();

      await completed;

      expect(repository.fetchCalls, 1);
      expect(pendingState, isA<ProfileDeleting>());
      expect(bloc.state, isA<ProfileAccountDeleted>());
    });

    test('Avatar upload is blocked during account deletion', () async {
      await load();

      repository.pendingDelete = Completer<void>();

      final completed = deleteAccount();

      await flush();

      bloc.add(
        const UpdateAvatarRequested(
          filePath: '/test/avatar.jpg',
        ),
      );

      await flush();

      repository.pendingDelete!.complete();

      await completed;

      expect(repository.uploadCalls, 0);
      expect(bloc.state, isA<ProfileAccountDeleted>());
    });

    test('Avatar reset is blocked during account deletion', () async {
      await load();

      repository.pendingDelete = Completer<void>();

      final completed = deleteAccount();

      await flush();

      bloc.add(const ResetAvatarRequested());

      await flush();

      repository.pendingDelete!.complete();

      await completed;

      expect(repository.resetCalls, 0);
      expect(bloc.state, isA<ProfileAccountDeleted>());
    });
  });

  // ==========================================================================
  // TERMINAL ACCOUNT STATE
  // ==========================================================================

  group('Account lifecycle — terminal state', () {
    test('Dashboard fetch cannot restore deleted profile', () async {
      await load();

      expect(
        await deleteAccount(),
        isA<ProfileAccountDeleted>(),
      );

      bloc.add(
        const FetchProfileEvent(locale: 'pl'),
      );

      await flush();

      expect(repository.fetchCalls, 1);
      expect(bloc.state, isA<ProfileAccountDeleted>());
    });

    test('Deleted account cannot modify avatar', () async {
      await load();
      await deleteAccount();

      bloc.add(
        const UpdateAvatarRequested(
          filePath: '/test/avatar.jpg',
        ),
      );

      bloc.add(const ResetAvatarRequested());

      await flush();

      expect(repository.uploadCalls, 0);
      expect(repository.resetCalls, 0);
      expect(bloc.state, isA<ProfileAccountDeleted>());
    });

    test('Late older dashboard cannot restore deleted account', () async {
      await load();

      final olderRequest = Completer<DashboardModel>();

      repository.pendingFetch = olderRequest;

      bloc.add(
        const FetchProfileEvent(locale: 'en'),
      );

      await flush();

      // A newer fetch completes while the older request is pending.
      await load();

      expect(
        await deleteAccount(),
        isA<ProfileAccountDeleted>(),
      );

      olderRequest.complete(repository.dashboard);

      await flush();

      expect(bloc.state, isA<ProfileAccountDeleted>());
    });
  });

  // ==========================================================================
  // AVATAR AND ACCOUNT OPERATION COORDINATION
  // ==========================================================================

  group('Account lifecycle — cross-operation integrity', () {
    test('Account deletion is blocked during avatar upload', () async {
      await load();

      repository.pendingUpload = Completer<String?>();

      bloc.add(
        const UpdateAvatarRequested(
          filePath: '/test/avatar.jpg',
        ),
      );

      await flush();

      bloc.add(const DeleteAccountRequested());

      await flush();

      repository.pendingUpload!.complete('new.jpg');

      await flush();

      expect(repository.deleteCalls, 0);
      expect(bloc.state, isA<ProfileLoaded>());

      expect(
        (bloc.state as ProfileLoaded).dashboard.user.avatarUrl,
        'new.jpg',
      );
    });

    test('Dashboard fetch does not interrupt avatar upload', () async {
      await load();

      repository.pendingUpload = Completer<String?>();

      bloc.add(
        const UpdateAvatarRequested(
          filePath: '/test/avatar.jpg',
        ),
      );

      await flush();

      bloc.add(
        const FetchProfileEvent(locale: 'en'),
      );

      await flush();

      final pendingState = bloc.state;

      repository.pendingUpload!.complete('new.jpg');

      await flush();

      expect(repository.fetchCalls, 1);
      expect(pendingState, isA<ProfileAvatarUpdating>());

      expect(
        (bloc.state as ProfileLoaded).dashboard.user.avatarUrl,
        'new.jpg',
      );
    });
  });
}
