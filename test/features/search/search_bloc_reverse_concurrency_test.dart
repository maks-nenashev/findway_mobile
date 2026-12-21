import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:findway_mobile/injection_container.dart' as di;

import 'package:findway_mobile/features/search/presentation/bloc/search_bloc.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_event.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_state.dart';

import 'search_bloc_concurrency_test.dart'
    show ConcurrentSearchRepository, PendingSearch;

import 'search_bloc_details_test.dart' show FakePostDetail;

// ============================================================
// FINDWAY — SEARCH / DETAILS CROSS-CONCURRENCY
// ============================================================

class ReverseConcurrencyRepository extends ConcurrentSearchRepository {
  @override
  Future<Map<String, dynamic>> getPostDetails({
    required int id,
    required String category,
    required String locale,
  }) async {
    return {
      'record': FakePostDetail(id),
      'translations': <String, dynamic>{
        'post.title': 'Record $id',
      },
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ReverseConcurrencyRepository repository;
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

    repository = ReverseConcurrencyRepository();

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

    repository.controlled = true;
  });

  tearDown(() async {
    for (final request in repository.requests) {
      if (!request.response.isCompleted) {
        request.succeed(-1);
      }
    }

    await pumpEventQueue();

    await bloc.close();
    await repository.requestStarted.close();
    await di.sl.reset();
  });

  // ==========================================================
  // HELPERS
  // ==========================================================

  Future<PendingSearch> startSearch(
    SearchEvent event,
  ) async {
    final started = repository.requestStarted.stream.first.timeout(timeout);

    bloc.add(event);

    return started;
  }

  Future<void> openDetails() async {
    final loaded = bloc.stream
        .firstWhere((state) => state is PostDetailsLoaded)
        .timeout(timeout);

    bloc.add(
      const LoadPostDetails(
        id: 202,
        category: 'people',
        locale: 'pl',
      ),
    );

    await loaded;

    expect(bloc.state, isA<PostDetailsLoaded>());
  }

  void verifyDetails() {
    expect(
      bloc.state,
      isA<PostDetailsLoaded>(),
      reason: 'Delayed search replaced active post details',
    );

    final state = bloc.state as PostDetailsLoaded;

    expect(
      (state.post as FakePostDetail).recordId,
      202,
    );
  }

  // ==========================================================
  // 1. SEARCH RESPONSE AFTER DETAILS
  // ==========================================================

  test(
    'Late search must not replace active post details',
    () async {
      final request = await startSearch(
        const PerformSearch(),
      );

      await openDetails();

      request.succeed(111);

      await pumpEventQueue();

      verifyDetails();
    },
  );

  // ==========================================================
  // 2. SEARCH ERROR AFTER DETAILS
  // ==========================================================

  test(
    'Late search error must not replace active post details',
    () async {
      final request = await startSearch(
        const PerformSearch(),
      );

      await openDetails();

      request.fail();

      await pumpEventQueue();

      verifyDetails();
    },
  );

  // ==========================================================
  // 3. PAGINATION RESPONSE AFTER DETAILS
  // ==========================================================

  test(
    'Late pagination must not replace active post details',
    () async {
      final request = await startSearch(
        const ChangePage(3),
      );

      await openDetails();

      request.succeed(303, page: 3);

      await pumpEventQueue();

      verifyDetails();
    },
  );

  // ==========================================================
  // 4. GEO SEARCH RESPONSE AFTER DETAILS
  // ==========================================================

  test(
    'Late geographic search must not replace post details',
    () async {
      final request = await startSearch(
        const SearchFilterChanged(
          lat: 51.7592,
          lng: 19.4560,
          radiusKm: 25,
        ),
      );

      await openDetails();

      request.succeed(404);

      await pumpEventQueue();

      verifyDetails();
    },
  );

  // ==========================================================
  // 5. TAB RESPONSE AFTER DETAILS
  // ==========================================================

  test(
    'Late tab search must not replace active post details',
    () async {
      final request = await startSearch(
        const ChangeTab(0),
      );

      await openDetails();

      request.succeed(505);

      await pumpEventQueue();

      verifyDetails();
    },
  );
}
