import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:findway_mobile/injection_container.dart' as di;

import 'package:findway_mobile/features/search/presentation/bloc/search_bloc.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_event.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_state.dart';

import 'fake_search_repository.dart';

// ============================================================
// FINDWAY — PAGINATION AND TAB STATE REGRESSION
// ============================================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeSearchRepository repository;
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

    repository = FakeSearchRepository();

    bloc = SearchBloc(
      repository: repository,
      initialLocale: 'pl',
    );

    final loaded = bloc.stream
        .firstWhere((state) => state is FiltersLoaded)
        .timeout(timeout);

    bloc.add(
      const LoadFilters(
        category: 'people',
        locale: 'pl',
      ),
    );

    await loaded;
  });

  tearDown(() async {
    await bloc.close();
    await di.sl.reset();
  });

  // ==========================================================
  // HELPERS
  // ==========================================================

  void preparePage(int page) {
    repository.searchResponse = {
      'results': [
        {
          'id': page * 100,
          'title': 'Page $page',
        },
      ],
      'pagination': {
        'page': page,
        'last_page': 10,
        'total': 100,
      },
    };
  }

  Future<SearchSuccess> execute(SearchEvent event) async {
    final previousCalls = repository.searchCalls;

    final completed = bloc.stream
        .skipWhile((state) => state is! ResultsLoading)
        .firstWhere(
          (state) => state is SearchSuccess || state is SearchError,
        )
        .timeout(timeout);

    bloc.add(event);

    final result = await completed;

    expect(result, isA<SearchSuccess>());

    expect(
      repository.searchCalls,
      previousCalls + 1,
      reason: 'Expected exactly one search request',
    );

    return result as SearchSuccess;
  }

  Future<void> updateFilter(
    String key,
    dynamic value,
  ) async {
    bloc.add(
      UpdateFilterValue(
        filterId: key,
        value: value,
      ),
    );

    await pumpEventQueue();
  }

  // ==========================================================
  // 1. PAGINATION
  // ==========================================================

  group('SearchBloc — pagination', () {
    for (final page in [1, 2, 5, 10]) {
      test('Loads requested page $page', () async {
        preparePage(page);

        final state = await execute(ChangePage(page));

        expect(state.currentPage, page);
        expect(state.lastPage, 10);
        expect(state.totalCount, 100);

        expect(
          repository.lastSearchFilters!['page'],
          page,
        );

        expect(
          state.results.first['id'],
          page * 100,
        );
      });
    }

    test('Pagination preserves category', () async {
      preparePage(3);

      await execute(const ChangePage(3));

      expect(repository.lastSearchCategory, 'people');
    });

    test('Pagination preserves locale', () async {
      preparePage(3);

      await execute(const ChangePage(3));

      expect(repository.lastSearchLocale, 'pl');
    });

    test('Pagination preserves ordinary filters', () async {
      await updateFilter('country', 'PL');
      await updateFilter('color', 'black');

      preparePage(4);

      await execute(const ChangePage(4));

      final filters = repository.lastSearchFilters!;

      expect(filters['country'], 'PL');
      expect(filters['color'], 'black');
      expect(filters['page'], 4);
    });

    test('Pagination preserves geographic filters', () async {
      await execute(
        const SearchFilterChanged(
          lat: 51.7592,
          lng: 19.4560,
          radiusKm: 25,
        ),
      );

      preparePage(2);

      await execute(const ChangePage(2));

      final filters = repository.lastSearchFilters!;

      expect(filters['search_lat'], 51.7592);
      expect(filters['search_lng'], 19.4560);
      expect(filters['radius_km'], 25);
      expect(filters['page'], 2);
    });

    test('New search resets pagination', () async {
      preparePage(7);

      await execute(const ChangePage(7));

      preparePage(1);

      final state = await execute(const PerformSearch());

      expect(state.currentPage, 1);
      expect(repository.lastSearchFilters!['page'], 1);
    });

    test('Pagination preserves previous state snapshot', () async {
      preparePage(2);

      final previous = await execute(const ChangePage(2));

      final snapshot = Map<String, dynamic>.from(
        previous.selectedValues,
      );

      preparePage(3);

      await execute(const ChangePage(3));

      expect(previous.currentPage, 2);
      expect(previous.selectedValues, snapshot);
    });
  });

  // ==========================================================
  // 2. TAB REQUEST PARAMETERS
  // ==========================================================

  group('SearchBloc — tab request parameters', () {
    test('First tab sends choice ID 1', () async {
      await execute(const ChangeTab(0));

      expect(
        repository.lastSearchFilters!['q[choice_id_eq]'],
        1,
      );
    });

    test('Second tab sends choice ID 2', () async {
      await execute(const ChangeTab(1));

      expect(
        repository.lastSearchFilters!['q[choice_id_eq]'],
        2,
      );
    });

    test('Tab switch resets pagination', () async {
      preparePage(6);

      await execute(const ChangePage(6));

      preparePage(1);

      final state = await execute(const ChangeTab(0));

      expect(state.currentPage, 1);
      expect(repository.lastSearchFilters!['page'], 1);
    });

    test('Tab switch preserves ordinary filters', () async {
      await updateFilter('country', 'PL');

      await execute(const ChangeTab(0));

      expect(repository.lastSearchFilters!['country'], 'PL');
    });

    test('Tab switch preserves geographic filters', () async {
      await execute(
        const SearchFilterChanged(
          lat: 51.7592,
          lng: 19.4560,
          radiusKm: 50,
        ),
      );

      await execute(const ChangeTab(0));

      final filters = repository.lastSearchFilters!;

      expect(filters['search_lat'], 51.7592);
      expect(filters['search_lng'], 19.4560);
      expect(filters['radius_km'], 50);
    });
  });

  // ==========================================================
  // 3. TAB STATE CONSISTENCY
  // ==========================================================

  group('SearchBloc — tab state consistency', () {
    test('First tab remains selected after search', () async {
      final state = await execute(const ChangeTab(0));

      expect(
        state.tabIndex,
        0,
        reason: 'First tab selection was lost after search',
      );

      expect(state.selectedValues['q[choice_id_eq]'], 1);
    });

    test('Second tab remains selected after search', () async {
      final state = await execute(const ChangeTab(1));

      expect(state.tabIndex, 1);
      expect(state.selectedValues['q[choice_id_eq]'], 2);
    });

    test('First tab survives pagination', () async {
      await execute(const ChangeTab(0));

      preparePage(3);

      final state = await execute(const ChangePage(3));

      expect(state.tabIndex, 0);
      expect(state.currentPage, 3);
      expect(state.selectedValues['q[choice_id_eq]'], 1);
    });

    test('First tab survives repeated search', () async {
      await execute(const ChangeTab(0));

      final state = await execute(const PerformSearch());

      expect(state.tabIndex, 0);
      expect(state.selectedValues['q[choice_id_eq]'], 1);
    });

    test('First tab survives sorting', () async {
      await execute(const ChangeTab(0));

      final state = await execute(
        const UpdateFilterValue(
          filterId: 'sort',
          value: 'created_at_desc',
        ),
      );

      expect(state.tabIndex, 0);
      expect(state.selectedValues['q[choice_id_eq]'], 1);
    });

    test('First tab survives geographic search', () async {
      await execute(const ChangeTab(0));

      final state = await execute(
        const SearchFilterChanged(
          lat: 51.7592,
          lng: 19.4560,
          radiusKm: 25,
        ),
      );

      expect(state.tabIndex, 0);
      expect(state.selectedValues['q[choice_id_eq]'], 1);
    });

    test('Switching tabs back and forth preserves selection', () async {
      await execute(const ChangeTab(1));
      await execute(const ChangeTab(0));
      await execute(const ChangeTab(1));

      final state = await execute(const ChangeTab(0));

      expect(state.tabIndex, 0);
      expect(state.selectedValues['q[choice_id_eq]'], 1);
    });
  });
}
