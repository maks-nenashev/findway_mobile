import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:findway_mobile/injection_container.dart' as di;

import 'package:findway_mobile/features/search/presentation/bloc/search_bloc.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_event.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_state.dart';

import 'fake_search_repository.dart';

// ============================================================
// FINDWAY — FILTERS AND GEOSPATIAL SEARCH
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

  Future<SearchSuccess> performSearch() async {
    final completed = bloc.stream
        .firstWhere((state) => state is SearchSuccess)
        .timeout(timeout);

    bloc.add(const PerformSearch());

    return (await completed) as SearchSuccess;
  }

  Future<SearchSuccess> updateGeo({
    double? lat,
    double? lng,
    double? radius,
  }) async {
    final completed = bloc.stream
        .firstWhere((state) => state is SearchSuccess)
        .timeout(timeout);

    bloc.add(
      SearchFilterChanged(
        lat: lat,
        lng: lng,
        radiusKm: radius,
      ),
    );

    return (await completed) as SearchSuccess;
  }

  // ==========================================================
  // 1. DYNAMIC FILTERS
  // ==========================================================

  group('SearchBloc — dynamic filters', () {
    test('String filter is stored', () async {
      await updateFilter('q[title_cont]', 'FindWay');

      expect(
        bloc.selectedValues['q[title_cont]'],
        'FindWay',
      );
    });

    test('Integer filter is stored', () async {
      await updateFilter('q[local_id_eq]', 123);

      expect(bloc.selectedValues['q[local_id_eq]'], 123);
    });

    test('Boolean false is preserved', () async {
      await updateFilter('verified', false);

      expect(bloc.selectedValues['verified'], isFalse);
    });

    test('Zero is preserved as a valid filter value', () async {
      await updateFilter('minimum', 0);

      expect(bloc.selectedValues['minimum'], 0);
    });

    test('Existing filter can be replaced', () async {
      await updateFilter('color', 'black');
      await updateFilter('color', 'white');

      expect(bloc.selectedValues['color'], 'white');
    });

    test('Null removes existing filter', () async {
      await updateFilter('color', 'black');
      await updateFilter('color', null);

      expect(
        bloc.selectedValues.containsKey('color'),
        isFalse,
      );
    });

    test('Multiple filters are preserved independently', () async {
      await updateFilter('country', 'PL');
      await updateFilter('region', 12);
      await updateFilter('color', 'black');

      final values = bloc.selectedValues;

      expect(values['country'], 'PL');
      expect(values['region'], 12);
      expect(values['color'], 'black');
    });

    test('Removing one filter preserves other filters', () async {
      await updateFilter('country', 'PL');
      await updateFilter('region', 12);

      await updateFilter('region', null);

      expect(bloc.selectedValues['country'], 'PL');
      expect(bloc.selectedValues.containsKey('region'), isFalse);
    });

    test('Ordinary filter does not automatically search', () async {
      final before = repository.searchCalls;

      await updateFilter('color', 'black');

      expect(repository.searchCalls, before);
    });

    test('Filters reach search repository', () async {
      await updateFilter('q[title_cont]', 'FindWay');
      await updateFilter('q[local_id_eq]', 5);

      await performSearch();

      final filters = repository.lastSearchFilters!;

      expect(filters['q[title_cont]'], 'FindWay');
      expect(filters['q[local_id_eq]'], 5);
    });
  });

  // ==========================================================
  // 2. AUTOMATIC SORTING
  // ==========================================================

  group('SearchBloc — automatic sorting', () {
    for (final key in ['sort', 'sort_by', 'order']) {
      test('$key triggers automatic search', () async {
        final before = repository.searchCalls;

        final completed = bloc.stream
            .firstWhere((state) => state is SearchSuccess)
            .timeout(timeout);

        bloc.add(
          UpdateFilterValue(
            filterId: key,
            value: 'created_at_desc',
          ),
        );

        await completed;

        expect(repository.searchCalls, before + 1);

        expect(
          repository.lastSearchFilters![key],
          'created_at_desc',
        );
      });
    }
  });

  // ==========================================================
  // 3. GEOSPATIAL SEARCH
  // ==========================================================

  group('SearchBloc — geospatial search', () {
    test('Latitude and longitude are preserved', () async {
      await updateGeo(
        lat: 51.7592,
        lng: 19.4560,
        radius: 25,
      );

      final filters = repository.lastSearchFilters!;

      expect(filters['search_lat'], 51.7592);
      expect(filters['search_lng'], 19.4560);
    });

    test('Search radius is preserved', () async {
      await updateGeo(
        lat: 51.7592,
        lng: 19.4560,
        radius: 50,
      );

      expect(
        repository.lastSearchFilters!['radius_km'],
        50,
      );
    });

    test('Negative coordinates are supported', () async {
      await updateGeo(
        lat: -33.8688,
        lng: -58.3816,
        radius: 10,
      );

      expect(bloc.selectedValues['search_lat'], -33.8688);
      expect(bloc.selectedValues['search_lng'], -58.3816);
    });

    test('Zero coordinates are valid', () async {
      await updateGeo(
        lat: 0,
        lng: 0,
        radius: 10,
      );

      expect(bloc.selectedValues['search_lat'], 0);
      expect(bloc.selectedValues['search_lng'], 0);
    });

    test('Radius update preserves coordinates', () async {
      await updateGeo(
        lat: 51.7592,
        lng: 19.4560,
        radius: 10,
      );

      await updateGeo(radius: 100);

      expect(bloc.selectedValues['search_lat'], 51.7592);
      expect(bloc.selectedValues['search_lng'], 19.4560);
      expect(bloc.selectedValues['radius_km'], 100);
    });

    test('Geo search preserves ordinary filters', () async {
      await updateFilter('country', 'PL');

      await updateGeo(
        lat: 51.7592,
        lng: 19.4560,
        radius: 25,
      );

      expect(
        repository.lastSearchFilters!['country'],
        'PL',
      );
    });

    test('Geo search triggers exactly one request', () async {
      final before = repository.searchCalls;

      await updateGeo(
        lat: 51.7592,
        lng: 19.4560,
        radius: 25,
      );

      expect(repository.searchCalls, before + 1);
    });

    test('Geo search resets pagination to first page', () async {
      await updateFilter('page', 8);

      await updateGeo(
        lat: 51.7592,
        lng: 19.4560,
        radius: 25,
      );

      expect(repository.lastSearchFilters!['page'], 1);
    });
  });

  // ==========================================================
  // 4. FILTER RESET
  // ==========================================================

  group('SearchBloc — filter reset', () {
    test('Category change clears previous filters', () async {
      await updateFilter('country', 'PL');
      await updateFilter('color', 'black');

      final loaded = bloc.stream
          .firstWhere((state) => state is FiltersLoaded)
          .timeout(timeout);

      bloc.add(
        const LoadFilters(
          category: 'animals',
          locale: 'pl',
        ),
      );

      await loaded;

      expect(bloc.activeCategory, 'animals');
      expect(bloc.selectedValues, isEmpty);
    });

    test('Category change clears geo search', () async {
      await updateGeo(
        lat: 51.7592,
        lng: 19.4560,
        radius: 25,
      );

      final loaded = bloc.stream
          .firstWhere((state) => state is FiltersLoaded)
          .timeout(timeout);

      bloc.add(
        const LoadFilters(
          category: 'things',
          locale: 'pl',
        ),
      );

      await loaded;

      expect(
        bloc.selectedValues.containsKey('search_lat'),
        isFalse,
      );

      expect(
        bloc.selectedValues.containsKey('search_lng'),
        isFalse,
      );

      expect(
        bloc.selectedValues.containsKey('radius_km'),
        isFalse,
      );
    });

    test('Explicit filter deletion clears geo parameters', () async {
      await updateGeo(
        lat: 51.7592,
        lng: 19.4560,
        radius: 25,
      );

      await updateFilter('search_lat', null);
      await updateFilter('search_lng', null);
      await updateFilter('radius_km', null);

      await performSearch();

      final filters = repository.lastSearchFilters!;

      expect(filters.containsKey('search_lat'), isFalse);
      expect(filters.containsKey('search_lng'), isFalse);
      expect(filters.containsKey('radius_km'), isFalse);
    });
  });

  // ==========================================================
  // 5. STATE IMMUTABILITY REGRESSION
  // ==========================================================

  group('SearchBloc — state immutability', () {
    test('PerformSearch must not mutate previous state', () async {
      await updateFilter('country', 'PL');

      final previous = bloc.state as FiltersLoaded;

      final snapshot = Map<String, dynamic>.from(
        previous.selectedValues,
      );

      await performSearch();

      expect(
        previous.selectedValues,
        snapshot,
        reason: 'Previously emitted state was mutated',
      );
    });

    test('ChangeTab must not mutate previous state', () async {
      final previous = bloc.state as FiltersLoaded;

      final snapshot = Map<String, dynamic>.from(
        previous.selectedValues,
      );

      final completed = bloc.stream
          .firstWhere((state) => state is SearchSuccess)
          .timeout(timeout);

      bloc.add(const ChangeTab(0));

      await completed;

      expect(
        previous.selectedValues,
        snapshot,
        reason: 'Tab change mutated previously emitted state',
      );
    });
  });

  // ==========================================================
  // GEO RESET — ACTUAL SEARCH PAGE EVENT SEQUENCE
  // ==========================================================

  test(
    'UI geo reset removes radius from outgoing search',
    () async {
      await updateFilter('country', 'PL');

      await updateGeo(
        lat: 51.7592,
        lng: 19.4560,
        radius: 50,
      );

      expect(bloc.selectedValues['radius_km'], 50);

      // Capture the number of completed search requests.
      final previousSearchCalls = repository.searchCalls;

      // Ignore intermediate SearchSuccess states emitted
      // by UpdateFilterValue.copyWith().
      // Wait for the actual search lifecycle.
      final completed = bloc.stream
          .skipWhile((state) => state is! ResultsLoading)
          .firstWhere(
            (state) => state is SearchSuccess || state is SearchError,
          )
          .timeout(timeout);

      // Точная последовательность из SearchPage.onGeoCleared.

      bloc.add(
        const UpdateFilterValue(
          filterId: 'search_lat',
          value: null,
        ),
      );

      bloc.add(
        const UpdateFilterValue(
          filterId: 'search_lng',
          value: null,
        ),
      );

      bloc.add(const PerformSearch());

      final result = await completed;

      expect(result, isA<SearchSuccess>());

      expect(
        repository.searchCalls,
        previousSearchCalls + 1,
        reason: 'Geo reset must trigger exactly one new search',
      );

      final filters = repository.lastSearchFilters!;

      expect(filters.containsKey('search_lat'), isFalse);
      expect(filters.containsKey('search_lng'), isFalse);

      expect(
        filters.containsKey('radius_km'),
        isFalse,
        reason: 'Geo radius remains after disabling geo search',
      );

      expect(filters['country'], 'PL');
    },
  );
}
