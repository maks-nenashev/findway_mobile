import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:findway_mobile/injection_container.dart' as di;

import 'package:findway_mobile/features/search/data/models/post_detail_model.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_bloc.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_event.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_state.dart';

import 'fake_search_repository.dart';

// ============================================================
// FINDWAY — ISOLATED POST DETAIL MODEL
// ============================================================

class FakePostDetail extends Fake implements PostDetailModel {
  final int recordId;

  FakePostDetail(this.recordId);

  @override
  String toString() => 'FakePostDetail($recordId)';
}

// ============================================================
// CONTROLLED POST DETAILS REQUEST
// ============================================================

class PendingDetails {
  final int id;
  final String category;
  final String locale;

  final response = Completer<Map<String, dynamic>>();

  PendingDetails({
    required this.id,
    required this.category,
    required this.locale,
  });

  void succeed() {
    response.complete({
      'record': FakePostDetail(id),
      'translations': <String, dynamic>{
        'post.title': 'Record $id',
      },
    });
  }

  void fail() {
    response.completeError(
      Exception('Post unavailable: $id'),
    );
  }
}

// ============================================================
// POST DETAILS REPOSITORY
// ============================================================

class DetailsRepository extends FakeSearchRepository {
  final requests = <PendingDetails>[];

  final started = StreamController<PendingDetails>.broadcast();

  @override
  Future<Map<String, dynamic>> getPostDetails({
    required int id,
    required String category,
    required String locale,
  }) async {
    final request = PendingDetails(
      id: id,
      category: category,
      locale: locale,
    );

    requests.add(request);

    started.add(request);

    return request.response.future;
  }
}

// ============================================================
// TEST SUITE
// ============================================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DetailsRepository repository;
  late SearchBloc bloc;

  const timeout = Duration(seconds: 3);

  setUp(() async {
    await di.sl.reset();

    SharedPreferences.setMockInitialValues({
      'locale': 'pl',
    });

    final prefs = await SharedPreferences.getInstance();

    di.sl.registerSingleton<SharedPreferences>(prefs);

    di.sl.registerSingleton<di.LocaleRepository>(
      di.LocaleRepository(prefs),
    );

    repository = DetailsRepository();

    bloc = SearchBloc(
      repository: repository,
      initialLocale: 'pl',
    );

    final initial = bloc.stream
        .firstWhere((state) => state is FiltersLoaded)
        .timeout(timeout);

    bloc.add(
      const LoadFilters(
        category: 'people',
        locale: 'pl',
      ),
    );

    await initial;
  });

  tearDown(() async {
    for (final request in repository.requests) {
      if (!request.response.isCompleted) {
        request.succeed();
      }
    }

    await pumpEventQueue();

    await bloc.close();
    await repository.started.close();
    await di.sl.reset();
  });

  // ==========================================================
  // HELPERS
  // ==========================================================

  Future<PendingDetails> startDetails(
    int id, {
    String category = 'people',
    String locale = 'pl',
  }) async {
    final started = repository.started.stream.first.timeout(timeout);

    bloc.add(
      LoadPostDetails(
        id: id,
        category: category,
        locale: locale,
      ),
    );

    return started;
  }

  Future<PostDetailsLoaded> completeDetails(
    PendingDetails request,
  ) async {
    final completed = bloc.stream
        .firstWhere(
          (state) => state is PostDetailsLoaded || state is SearchError,
        )
        .timeout(timeout);

    request.succeed();

    final state = await completed;

    expect(state, isA<PostDetailsLoaded>());

    return state as PostDetailsLoaded;
  }

  Future<SearchSuccess> restoreSearch() async {
    final restored = bloc.stream
        .firstWhere((state) => state is SearchSuccess)
        .timeout(timeout);

    bloc.add(RestoreSearch());

    return (await restored) as SearchSuccess;
  }

  int currentPostId() {
    final state = bloc.state as PostDetailsLoaded;

    return (state.post as FakePostDetail).recordId;
  }

  // ==========================================================
  // 1. BASIC POST DETAILS
  // ==========================================================

  group('PostDetails — loading', () {
    test('Opening post emits loading state', () async {
      final request = await startDetails(101);

      expect(bloc.state, isA<PostDetailsLoading>());

      await completeDetails(request);
    });

    test('Correct post is loaded', () async {
      final request = await startDetails(101);

      await completeDetails(request);

      expect(currentPostId(), 101);
    });

    for (final category in ['people', 'animals', 'things']) {
      test('Correct details category: $category', () async {
        final request = await startDetails(
          123,
          category: category,
        );

        expect(request.id, 123);
        expect(request.category, category);
        expect(request.locale, 'pl');

        await completeDetails(request);
      });
    }

    test('Selected locale reaches details repository', () async {
      final request = await startDetails(
        101,
        locale: 'uk',
      );

      expect(request.locale, 'uk');

      final state = await completeDetails(request);

      expect(state.currentLocale, 'uk');
    });

    test('Detail translation keys are merged', () async {
      final request = await startDetails(101);

      final state = await completeDetails(request);

      expect(
        state.uiTranslations['post.title'],
        'Record 101',
      );

      expect(
        state.uiTranslations['search.title'],
        'Wyszukiwanie',
      );
    });

    test('Opening details preserves search results', () async {
      final request = await startDetails(101);

      final state = await completeDetails(request);

      expect(state.searchResults.length, 2);
      expect(state.searchResults.first['id'], 101);
      expect(state.searchResults.last['id'], 102);
    });

    test('Details request does not repeat search', () async {
      final before = repository.searchCalls;

      final request = await startDetails(101);

      await completeDetails(request);

      expect(repository.searchCalls, before);
      expect(repository.requests.length, 1);
    });
  });

  // ==========================================================
  // 2. ERROR HANDLING
  // ==========================================================

  group('PostDetails — error handling', () {
    test('Failed details request emits SearchError', () async {
      final request = await startDetails(101);

      final failed = bloc.stream
          .firstWhere((state) => state is SearchError)
          .timeout(timeout);

      request.fail();

      final state = await failed as SearchError;

      expect(state.currentLocale, 'pl');
      expect(state.message, contains('Post unavailable'));
    });

    test('Details loading recovers after failure', () async {
      final first = await startDetails(101);

      final failed = bloc.stream
          .firstWhere((state) => state is SearchError)
          .timeout(timeout);

      first.fail();

      await failed;

      final second = await startDetails(202);

      await completeDetails(second);

      expect(currentPostId(), 202);
    });
  });

  // ==========================================================
  // 3. RESTORE SEARCH
  // ==========================================================

  group('PostDetails — restore search', () {
    test('RestoreSearch restores cached records', () async {
      final request = await startDetails(101);

      await completeDetails(request);

      final restored = await restoreSearch();

      expect(restored.results.length, 2);
      expect(restored.results.first['id'], 101);
      expect(restored.results.last['id'], 102);
    });

    test('RestoreSearch preserves pagination metadata', () async {
      final request = await startDetails(101);

      await completeDetails(request);

      final restored = await restoreSearch();

      expect(restored.currentPage, 1);
      expect(restored.lastPage, 5);
      expect(restored.totalCount, 10);
    });

    test('RestoreSearch does not repeat network search', () async {
      final before = repository.searchCalls;

      final request = await startDetails(101);

      await completeDetails(request);

      await restoreSearch();

      expect(repository.searchCalls, before);
    });

    test('RestoreSearch preserves active category', () async {
      final request = await startDetails(101);

      await completeDetails(request);

      await restoreSearch();

      expect(bloc.activeCategory, 'people');
    });

    test('RestoreSearch preserves selected tab', () async {
      final completed = bloc.stream
          .skipWhile((state) => state is! ResultsLoading)
          .firstWhere((state) => state is SearchSuccess)
          .timeout(timeout);

      bloc.add(const ChangeTab(0));

      await completed;

      final request = await startDetails(101);

      await completeDetails(request);

      final restored = await restoreSearch();

      expect(restored.tabIndex, 0);
      expect(restored.selectedValues['q[choice_id_eq]'], 1);
    });
  });

  // ==========================================================
  // 4. DETAILS CONCURRENCY REGRESSION
  // ==========================================================

  group('PostDetails — concurrency', () {
    test('Late first post must not overwrite second post', () async {
      final first = await startDetails(101);
      final second = await startDetails(202);

      await completeDetails(second);

      expect(currentPostId(), 202);

      first.succeed();

      await pumpEventQueue();

      expect(
        currentPostId(),
        202,
        reason: 'Delayed response replaced selected post',
      );
    });

    test('Late error must not replace newer post', () async {
      final first = await startDetails(101);
      final second = await startDetails(202);

      await completeDetails(second);

      first.fail();

      await pumpEventQueue();

      expect(bloc.state, isA<PostDetailsLoaded>());
      expect(currentPostId(), 202);
    });

    test('Late details must not overwrite restored search', () async {
      final request = await startDetails(101);

      await restoreSearch();

      request.succeed();

      await pumpEventQueue();

      expect(
        bloc.state,
        isA<SearchSuccess>(),
        reason: 'Delayed post reopened after RestoreSearch',
      );
    });

    test('Late details error must not replace restored search', () async {
      final request = await startDetails(101);

      await restoreSearch();

      request.fail();

      await pumpEventQueue();

      expect(
        bloc.state,
        isA<SearchSuccess>(),
        reason: 'Delayed error replaced restored search',
      );
    });

    test('Stale details must not overwrite translation cache', () async {
      final first = await startDetails(101);
      final second = await startDetails(202);

      await completeDetails(second);

      first.succeed();

      await pumpEventQueue();

      expect(
        bloc.cachedTranslations['post.title'],
        'Record 202',
        reason: 'Stale post modified translation cache',
      );
    });
  });
}
