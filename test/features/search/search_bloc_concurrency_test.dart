import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:findway_mobile/injection_container.dart' as di;

import 'package:findway_mobile/features/search/presentation/bloc/search_bloc.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_event.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_state.dart';

import 'fake_search_repository.dart';

// ============================================================
// FINDWAY — CONTROLLED SEARCH REQUEST
// ============================================================

class PendingSearch {
  final String category;
  final String locale;
  final Map<String, dynamic> filters;

  final response = Completer<Map<String, dynamic>>();

  PendingSearch({
    required this.category,
    required this.locale,
    required this.filters,
  });

  void succeed(int id, {int page = 1}) {
    response.complete({
      'results': [
        {
          'id': id,
          'title': 'Record $id',
        },
      ],
      'pagination': {
        'page': page,
        'last_page': 10,
        'total': 100,
      },
    });
  }

  void fail() {
    response.completeError(
      Exception('Delayed search failure'),
    );
  }
}

// ============================================================
// CONTROLLED ASYNC REPOSITORY
// ============================================================

class ConcurrentSearchRepository extends FakeSearchRepository {
  final requests = <PendingSearch>[];

  bool controlled = false;

  final requestStarted = StreamController<PendingSearch>.broadcast();

  @override
  Future<Map<String, dynamic>> search({
    required String category,
    required Map<String, dynamic> filters,
    required String locale,
  }) async {
    if (!controlled) {
      return super.search(
        category: category,
        filters: filters,
        locale: locale,
      );
    }

    final request = PendingSearch(
      category: category,
      locale: locale,
      filters: Map<String, dynamic>.from(filters),
    );

    requests.add(request);

    requestStarted.add(request);

    return request.response.future;
  }
}

// ============================================================
// SEARCH CONCURRENCY REGRESSION TESTS
// ============================================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ConcurrentSearchRepository repository;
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

    repository = ConcurrentSearchRepository();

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
  // START REQUEST AND WAIT UNTIL IT REACHES REPOSITORY
  // ==========================================================

  Future<PendingSearch> startRequest(
    SearchEvent event,
  ) async {
    final started = repository.requestStarted.stream.first.timeout(timeout);

    bloc.add(event);

    return started;
  }

  // ==========================================================
  // COMPLETE NEWER REQUEST FIRST
  // ==========================================================

  Future<void> completeLatest(
    PendingSearch request,
    int id, {
    int page = 1,
  }) async {
    final completed = bloc.stream.firstWhere((state) {
      if (state is SearchSuccess) {
        return state.results.isNotEmpty && state.results.first['id'] == id;
      }

      if (state is FiltersLoaded) {
        return state.results.isNotEmpty && state.results.first['id'] == id;
      }

      return false;
    }).timeout(timeout);

    request.succeed(id, page: page);

    await completed;
  }

  // ==========================================================
  // VERIFY CURRENT RESULT
  // ==========================================================

  void expectResult(int expectedId) {
    final state = bloc.state;

    if (state is SearchSuccess) {
      expect(state.results.first['id'], expectedId);
      return;
    }

    if (state is FiltersLoaded) {
      expect(state.results.first['id'], expectedId);
      return;
    }

    fail('Unexpected final state: $state');
  }

  // ==========================================================
  // 1. CATEGORY SWITCH
  // ==========================================================

  test(
    'Late People response must not overwrite Animals',
    () async {
      final first = await startRequest(
        const LoadFilters(
          category: 'people',
          locale: 'pl',
        ),
      );

      final second = await startRequest(
        const LoadFilters(
          category: 'animals',
          locale: 'pl',
        ),
      );

      expect(first.category, 'people');
      expect(second.category, 'animals');

      await completeLatest(second, 202);

      first.succeed(101);

      await pumpEventQueue();

      expectResult(202);
      expect(bloc.activeCategory, 'animals');
    },
  );

  // ==========================================================
  // 2. PAGINATION RACE
  // ==========================================================

  test(
    'Late page 2 must not overwrite page 3',
    () async {
      final first = await startRequest(
        const ChangePage(2),
      );

      final second = await startRequest(
        const ChangePage(3),
      );

      expect(first.filters['page'], 2);
      expect(second.filters['page'], 3);

      await completeLatest(second, 303, page: 3);

      first.succeed(202, page: 2);

      await pumpEventQueue();

      expectResult(303);

      final state = bloc.state as SearchSuccess;

      expect(state.currentPage, 3);
    },
  );

  // ==========================================================
  // 3. CONCURRENT SEARCH REQUESTS
  // ==========================================================

  test(
    'Older PerformSearch must not overwrite newer results',
    () async {
      final first = await startRequest(
        const PerformSearch(),
      );

      final second = await startRequest(
        const PerformSearch(),
      );

      await completeLatest(second, 222);

      first.succeed(111);

      await pumpEventQueue();

      expectResult(222);
    },
  );

  // ==========================================================
  // 4. FILTER CHANGE DURING SEARCH
  // ==========================================================

  test(
    'Late search must not overwrite newer filter results',
    () async {
      bloc.add(
        const UpdateFilterValue(
          filterId: 'color',
          value: 'black',
        ),
      );

      await pumpEventQueue();

      final first = await startRequest(
        const PerformSearch(),
      );

      bloc.add(
        const UpdateFilterValue(
          filterId: 'color',
          value: 'white',
        ),
      );

      await pumpEventQueue();

      final second = await startRequest(
        const PerformSearch(),
      );

      expect(first.filters['color'], 'black');
      expect(second.filters['color'], 'white');

      await completeLatest(second, 222);

      first.succeed(111);

      await pumpEventQueue();

      expectResult(222);
      expect(bloc.selectedValues['color'], 'white');
    },
  );

  // ==========================================================
  // 5. LANGUAGE SWITCH DURING SEARCH
  // ==========================================================

  test(
    'Old locale search must not overwrite new locale results',
    () async {
      final first = await startRequest(
        const PerformSearch(),
      );

      final second = await startRequest(
        const ChangeLocale('uk'),
      );

      expect(first.locale, 'pl');
      expect(second.locale, 'uk');

      await completeLatest(second, 222);

      first.succeed(111);

      await pumpEventQueue();

      expectResult(222);
      expect(bloc.currentLocale, 'uk');
    },
  );

  // ==========================================================
  // 6. STALE ERROR RESPONSE
  // ==========================================================

  test(
    'Late failure must not replace successful search',
    () async {
      final first = await startRequest(
        const PerformSearch(),
      );

      final second = await startRequest(
        const PerformSearch(),
      );

      await completeLatest(second, 222);

      first.fail();

      await pumpEventQueue();

      expectResult(222);
      expect(bloc.state, isNot(isA<SearchError>()));
    },
  );

  // ==========================================================
  // 7. TAB SWITCH DURING SEARCH
  // ==========================================================

  test(
    'Late first tab response must not overwrite second tab',
    () async {
      final first = await startRequest(
        const ChangeTab(0),
      );

      final second = await startRequest(
        const ChangeTab(1),
      );

      expect(first.filters['q[choice_id_eq]'], 1);
      expect(second.filters['q[choice_id_eq]'], 2);

      await completeLatest(second, 222);

      first.succeed(111);

      await pumpEventQueue();

      expectResult(222);

      final state = bloc.state as SearchSuccess;

      expect(state.tabIndex, 1);
    },
  );

  // ==========================================================
  // 8. GEOLOCATION RACE
  // ==========================================================

  test(
    'Late geographic search must not overwrite new location',
    () async {
      final first = await startRequest(
        const SearchFilterChanged(
          lat: 51.7592,
          lng: 19.4560,
          radiusKm: 25,
        ),
      );

      final second = await startRequest(
        const SearchFilterChanged(
          lat: 52.2297,
          lng: 21.0122,
          radiusKm: 50,
        ),
      );

      expect(first.filters['radius_km'], 25);
      expect(second.filters['radius_km'], 50);

      await completeLatest(second, 222);

      first.succeed(111);

      await pumpEventQueue();

      expectResult(222);
      expect(bloc.selectedValues['radius_km'], 50);
    },
  );
}
