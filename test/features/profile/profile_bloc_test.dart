import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/profile/data/models/dashboard_model.dart';
import 'package:findway_mobile/features/profile/data/repositories/profile_repository.dart';
import 'package:findway_mobile/features/profile/presentation/bloc/profile_bloc.dart';
import 'package:findway_mobile/features/profile/presentation/bloc/profile_event.dart';
import 'package:findway_mobile/features/profile/presentation/bloc/profile_state.dart';

// =============================================================================
// ISOLATED PROFILE REPOSITORY
// =============================================================================

DashboardModel dashboardModel({
  String username = 'TestUser',
  String avatar = 'old.jpg',
}) {
  return DashboardModel.fromJson({
    'user': {
      'id': 42,
      'username': username,
      'email': 'user@example.com',
      'avatar_url': avatar,
    },
    'stats': {
      'total_ads': 15,
      'unread_messages': 3,
    },
    'ads_sections': [
      {
        'category': 'things',
        'items': [
          {'id': 101, 'title': 'Lost phone'},
        ],
      },
    ],
  });
}

class FakeProfileRepository extends Fake implements ProfileRepository {
  int fetchCalls = 0;
  int uploadCalls = 0;
  int resetCalls = 0;

  String? lastLocale;
  String? lastFilePath;

  DashboardModel dashboard = dashboardModel();

  String? uploadedAvatar = 'new.jpg';
  String? resetAvatarUrl;

  Object? fetchFailure;
  Object? uploadFailure;
  Object? resetFailure;

  final pendingFetches = <Completer<DashboardModel>>[];

  final activeFetches = <Completer<DashboardModel>>[];

  Completer<String?>? pendingUpload;
  Completer<String?>? pendingReset;

  @override
  Future<DashboardModel> getDashboard({
    required String locale,
  }) async {
    fetchCalls++;
    lastLocale = locale;

    final failure = fetchFailure;

    if (failure != null) {
      throw failure;
    }

    if (pendingFetches.isNotEmpty) {
      final pending = pendingFetches.removeAt(0);

      activeFetches.add(pending);

      return pending.future;
    }

    return dashboard;
  }

  @override
  Future<String?> uploadAvatar(String filePath) async {
    uploadCalls++;
    lastFilePath = filePath;

    final failure = uploadFailure;

    if (failure != null) {
      throw failure;
    }

    if (pendingUpload != null) {
      return pendingUpload!.future;
    }

    return uploadedAvatar;
  }

  @override
  Future<String?> resetAvatar() async {
    resetCalls++;

    final failure = resetFailure;

    if (failure != null) {
      throw failure;
    }

    if (pendingReset != null) {
      return pendingReset!.future;
    }

    return resetAvatarUrl;
  }
}

// =============================================================================
// PROFILE BLOC REGRESSION TESTS
// =============================================================================

void main() {
  late FakeProfileRepository repository;
  late ProfileBloc bloc;

  const timeout = Duration(seconds: 3);

  setUp(() {
    repository = FakeProfileRepository();

    bloc = ProfileBloc(
      repository: repository,
    );
  });

  tearDown(() async {
    for (final pending in [
      ...repository.pendingFetches,
      ...repository.activeFetches,
    ]) {
      if (!pending.isCompleted) {
        pending.complete(repository.dashboard);
      }
    }

    final upload = repository.pendingUpload;
    final reset = repository.pendingReset;

    if (upload != null && !upload.isCompleted) {
      upload.complete('new.jpg');
    }

    if (reset != null && !reset.isCompleted) {
      reset.complete(null);
    }

    await bloc.close();
  });

  Future<void> flush() async {
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }

  Future<ProfileState> load({
    String locale = 'pl',
  }) {
    final completed = bloc.stream
        .firstWhere(
          (state) => state is ProfileLoaded || state is ProfileError,
        )
        .timeout(timeout);

    bloc.add(
      FetchProfileEvent(locale: locale),
    );

    return completed;
  }

  Future<ProfileState> upload() {
    final completed = bloc.stream
        .firstWhere(
          (state) => state is ProfileLoaded || state is ProfileAvatarError,
        )
        .timeout(timeout);

    bloc.add(
      const UpdateAvatarRequested(
        filePath: '/test/avatar.jpg',
      ),
    );

    return completed;
  }

  Future<ProfileState> reset() {
    final completed = bloc.stream
        .firstWhere(
          (state) => state is ProfileLoaded || state is ProfileAvatarError,
        )
        .timeout(timeout);

    bloc.add(const ResetAvatarRequested());

    return completed;
  }

  // ==========================================================================
  // PROFILE LOADING
  // ==========================================================================

  group('ProfileBloc — dashboard loading', () {
    test('Initial state performs no request', () {
      expect(bloc.state, isA<ProfileInitial>());
      expect(repository.fetchCalls, 0);
    });

    test('Loading emits ProfileLoading and ProfileLoaded', () async {
      final states = bloc.stream.take(2).toList().timeout(timeout);

      bloc.add(
        const FetchProfileEvent(locale: 'pl'),
      );

      final result = await states;

      expect(result[0], isA<ProfileLoading>());
      expect(result[1], isA<ProfileLoaded>());
    });

    test('Locale and dashboard are preserved', () async {
      final state = await load(
        locale: 'be_fr',
      ) as ProfileLoaded;

      expect(repository.lastLocale, 'be_fr');
      expect(repository.fetchCalls, 1);
      expect(state.dashboard, same(repository.dashboard));
    });

    test('Fetch failure emits ProfileError', () async {
      repository.fetchFailure = Exception('Network failure');

      expect(await load(), isA<ProfileError>());
    });

    test('Profile loading recovers after failure', () async {
      repository.fetchFailure = Exception('Temporary error');

      expect(await load(), isA<ProfileError>());

      repository.fetchFailure = null;

      expect(await load(), isA<ProfileLoaded>());
    });
  });

  // ==========================================================================
  // AVATAR UPLOAD
  // ==========================================================================

  group('ProfileBloc — avatar update', () {
    test('Avatar update preserves the remaining dashboard', () async {
      final initial = await load() as ProfileLoaded;

      final result = await upload() as ProfileLoaded;

      expect(repository.uploadCalls, 1);
      expect(repository.lastFilePath, '/test/avatar.jpg');

      expect(result.dashboard.user.avatarUrl, 'new.jpg');
      expect(result.dashboard.user.id, 42);
      expect(result.dashboard.user.username, 'TestUser');
      expect(result.dashboard.user.email, 'user@example.com');

      expect(
        result.dashboard.stats,
        same(initial.dashboard.stats),
      );

      expect(
        result.dashboard.sections,
        same(initial.dashboard.sections),
      );

      expect(initial.dashboard.user.avatarUrl, 'old.jpg');
    });

    test('Avatar upload remains in progress while pending', () async {
      await load();

      repository.pendingUpload = Completer<String?>();

      final completed = upload();

      await flush();

      final pendingState = bloc.state;

      repository.pendingUpload!.complete('new.jpg');

      await completed;

      expect(pendingState, isA<ProfileAvatarUpdating>());
      expect(bloc.state, isA<ProfileLoaded>());
    });

    test('Null avatar URL clears previous avatar', () async {
      await load();

      repository.uploadedAvatar = null;

      final result = await upload() as ProfileLoaded;

      expect(result.dashboard.user.avatarUrl, isNull);
    });

    test('Empty avatar URL clears previous avatar', () async {
      await load();

      repository.uploadedAvatar = '';

      final result = await upload() as ProfileLoaded;

      expect(result.dashboard.user.avatarUrl, isNull);
    });

    test('Upload error preserves original dashboard', () async {
      final initial = await load() as ProfileLoaded;

      repository.uploadFailure = Exception('Upload failed');

      final result = await upload() as ProfileAvatarError;

      expect(result.message, 'Upload failed');

      expect(
        result.dashboard,
        same(initial.dashboard),
      );

      expect(result.dashboard.user.avatarUrl, 'old.jpg');
    });

    test('Upload retries successfully after failure', () async {
      await load();

      repository.uploadFailure = Exception('Temporary error');

      expect(await upload(), isA<ProfileAvatarError>());

      repository.uploadFailure = null;

      expect(await upload(), isA<ProfileLoaded>());
      expect(repository.uploadCalls, 2);
    });

    test('Upload without loaded dashboard is ignored', () async {
      bloc.add(
        const UpdateAvatarRequested(
          filePath: '/test/avatar.jpg',
        ),
      );

      await flush();

      expect(repository.uploadCalls, 0);
      expect(bloc.state, isA<ProfileInitial>());
    });
  });

  // ==========================================================================
  // AVATAR RESET
  // ==========================================================================

  group('ProfileBloc — avatar reset', () {
    test('Reset applies default avatar URL', () async {
      await load();

      repository.resetAvatarUrl = 'default.jpg';

      final result = await reset() as ProfileLoaded;

      expect(result.dashboard.user.avatarUrl, 'default.jpg');
      expect(result.dashboard.stats.totalAds, 15);
      expect(result.dashboard.stats.unreadMessages, 3);
    });

    test('Reset supports null default avatar', () async {
      await load();

      repository.resetAvatarUrl = null;

      final result = await reset() as ProfileLoaded;

      expect(result.dashboard.user.avatarUrl, isNull);
    });

    test('Failed reset preserves previous dashboard', () async {
      final initial = await load() as ProfileLoaded;

      repository.resetFailure = Exception('Reset failed');

      final result = await reset() as ProfileAvatarError;

      expect(result.message, 'Reset failed');

      expect(
        result.dashboard,
        same(initial.dashboard),
      );

      expect(result.dashboard.user.avatarUrl, 'old.jpg');
    });

    test('Reset without loaded dashboard is ignored', () async {
      bloc.add(const ResetAvatarRequested());

      await flush();

      expect(repository.resetCalls, 0);
      expect(bloc.state, isA<ProfileInitial>());
    });
  });

  // ==========================================================================
  // FETCH RESPONSE CONCURRENCY
  // ==========================================================================

  group('ProfileBloc — fetch concurrency', () {
    test('Late dashboard cannot overwrite newer profile', () async {
      final first = Completer<DashboardModel>();
      final second = Completer<DashboardModel>();

      repository.pendingFetches.addAll([first, second]);

      bloc.add(
        const FetchProfileEvent(locale: 'pl'),
      );

      await flush();

      bloc.add(
        const FetchProfileEvent(locale: 'en'),
      );

      await flush();

      second.complete(
        dashboardModel(username: 'New profile'),
      );

      await flush();

      first.complete(
        dashboardModel(username: 'Old profile'),
      );

      await flush();

      expect(repository.fetchCalls, 2);

      final state = bloc.state as ProfileLoaded;

      expect(
        state.dashboard.user.username,
        'New profile',
      );
    });

    test('Late dashboard error cannot replace newer profile', () async {
      final first = Completer<DashboardModel>();
      final second = Completer<DashboardModel>();

      repository.pendingFetches.addAll([first, second]);

      bloc.add(
        const FetchProfileEvent(locale: 'pl'),
      );

      await flush();

      bloc.add(
        const FetchProfileEvent(locale: 'en'),
      );

      await flush();

      second.complete(
        dashboardModel(username: 'Current profile'),
      );

      await flush();

      first.completeError(
        Exception('Delayed failure'),
      );

      await flush();

      expect(bloc.state, isA<ProfileLoaded>());

      expect(
        (bloc.state as ProfileLoaded).dashboard.user.username,
        'Current profile',
      );
    });
  });

  // ==========================================================================
  // AVATAR MUTATION CONCURRENCY
  // ==========================================================================

  group('ProfileBloc — avatar concurrency', () {
    test('Reset is allowed after successful upload', () async {
      await load();

      final uploaded = await upload() as ProfileLoaded;

      expect(uploaded.dashboard.user.avatarUrl, 'new.jpg');

      repository.resetAvatarUrl = 'default.jpg';

      final result = await reset() as ProfileLoaded;

      expect(result.dashboard.user.avatarUrl, 'default.jpg');
      expect(repository.uploadCalls, 1);
      expect(repository.resetCalls, 1);
    });

    test('Reset can retry after failure', () async {
      await load();

      repository.resetFailure = Exception('Temporary error');

      expect(await reset(), isA<ProfileAvatarError>());

      repository.resetFailure = null;

      final result = await reset() as ProfileLoaded;

      expect(result.dashboard.user.avatarUrl, isNull);
      expect(repository.resetCalls, 2);
    });

    test('Pending upload prevents duplicate upload', () async {
      await load();

      repository.pendingUpload = Completer<String?>();

      final completed = upload();

      await flush();

      bloc.add(
        const UpdateAvatarRequested(
          filePath: '/test/avatar.jpg',
        ),
      );

      await flush();

      repository.pendingUpload!.complete('new.jpg');

      await completed;
      await flush();

      expect(repository.uploadCalls, 1);
    });

    test('Pending reset prevents duplicate reset', () async {
      await load();

      repository.pendingReset = Completer<String?>();

      final completed = reset();

      await flush();

      bloc.add(const ResetAvatarRequested());

      await flush();

      repository.pendingReset!.complete(null);

      await completed;
      await flush();

      expect(repository.resetCalls, 1);
    });

    test('Pending upload prevents concurrent avatar reset', () async {
      await load();

      repository.pendingUpload = Completer<String?>();

      final completed = upload();

      await flush();

      bloc.add(const ResetAvatarRequested());

      await flush();

      repository.pendingUpload!.complete('new.jpg');

      await completed;
      await flush();

      expect(
        repository.resetCalls,
        0,
        reason: 'Avatar operations must not execute concurrently',
      );

      expect(
        (bloc.state as ProfileLoaded).dashboard.user.avatarUrl,
        'new.jpg',
      );
    });
  });
}
