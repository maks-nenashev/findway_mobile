import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:findway_mobile/injection_container.dart' as di;

import 'package:findway_mobile/features/search/presentation/bloc/search_bloc.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_event.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_state.dart';

import 'fake_search_repository.dart';

// ============================================================
// FINDWAY — SEARCH BLOC INITIALIZATION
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
  });

  tearDown(() async {
    await bloc.close();
    await di.sl.reset();
  });

  // ==========================================================
  // HELPER — LOAD CATEGORY
  // ==========================================================

  Future<SearchState> loadCategory({
    String category = 'people',
    String locale = 'pl',
  }) async {
    final completed = bloc.stream
        .firstWhere(
          (state) => state is FiltersLoaded || state is SearchError,
        )
        .timeout(timeout);

    bloc.add(
      LoadFilters(
        category: category,
        locale: locale,
      ),
    );

    return completed;
  }

  // ==========================================================
  // 1. INITIAL STATE
  // ==========================================================

  group('SearchBloc — initialization', () {
    test('Initial state is SearchInitial', () {
      expect(bloc.state, isA<SearchInitial>());
    });

    test('Initial locale is preserved', () {
      expect(bloc.currentLocale, 'pl');
    });

    test('Initial category is empty', () {
      expect(bloc.activeCategory, isEmpty);
    });

    test('Initial filters are empty', () {
      expect(bloc.selectedValues, isEmpty);
    });

    test('Initialization performs no HTTP requests', () {
      expect(repository.filtersCalls, 0);
      expect(repository.searchCalls, 0);
    });
  });

  // ==========================================================
  // 2. CATEGORY LOADING
  // ==========================================================

  group('SearchBloc — category loading', () {
    for (final category in ['people', 'animals', 'things']) {
      test('Loads category: $category', () async {
        final state = await loadCategory(
          category: category,
        );

        expect(state, isA<FiltersLoaded>());

        final loaded = state as FiltersLoaded;

        expect(loaded.currentCategory, category);
        expect(bloc.activeCategory, category);

        expect(repository.lastFiltersCategory, category);
        expect(repository.lastSearchCategory, category);

        expect(repository.filtersCalls, 1);
        expect(repository.searchCalls, 1);
      });
    }

    test('Loading produces correct state sequence', () async {
      final states = bloc.stream.take(2).toList().timeout(timeout);

      await loadCategory();

      final emitted = await states;

      expect(emitted[0], isA<SearchLoading>());
      expect(emitted[1], isA<FiltersLoaded>());
    });

    test('Selected locale reaches both requests', () async {
      await loadCategory(locale: 'uk');

      expect(repository.lastFiltersLocale, 'uk');
      expect(repository.lastSearchLocale, 'uk');
      expect(bloc.currentLocale, 'uk');
    });

    test('Empty locale falls back to current locale', () async {
      await loadCategory(locale: '');

      expect(repository.lastFiltersLocale, 'pl');
      expect(repository.lastSearchLocale, 'pl');
    });
  });

  // ==========================================================
  // 3. SEARCH RESPONSE AND PAGINATION
  // ==========================================================

  group('SearchBloc — response adapter', () {
    test('Search results are preserved', () async {
      final state = await loadCategory();

      final loaded = state as FiltersLoaded;

      expect(loaded.results.length, 2);
      expect(loaded.results.first['id'], 101);
      expect(loaded.results.last['id'], 102);
    });

    test('Pagination metadata is preserved', () async {
      final state = await loadCategory();

      final loaded = state as FiltersLoaded;

      expect(loaded.currentPage, 1);
      expect(loaded.lastPage, 5);
      expect(loaded.totalCount, 10);
    });

    test('String pagination values are converted', () async {
      repository.searchResponse = {
        'results': [],
        'pagination': {
          'page': '2',
          'last_page': '7',
          'total': '125',
        },
      };

      final state = await loadCategory();

      final loaded = state as FiltersLoaded;

      expect(loaded.currentPage, 2);
      expect(loaded.lastPage, 7);
      expect(loaded.totalCount, 125);
    });

    test('Alternative records response is supported', () async {
      repository.searchResponse = {
        'records': [
          {'id': 777},
        ],
        'pagination': {
          'page': 1,
          'pages': 3,
          'count': 15,
        },
      };

      final state = await loadCategory();

      final loaded = state as FiltersLoaded;

      expect(loaded.results.first['id'], 777);
      expect(loaded.lastPage, 3);
      expect(loaded.totalCount, 15);
    });

    test('Empty search response is valid', () async {
      repository.searchResponse = {
        'results': [],
      };

      final state = await loadCategory();

      final loaded = state as FiltersLoaded;

      expect(loaded.results, isEmpty);
      expect(loaded.currentPage, 1);
      expect(loaded.lastPage, 1);
      expect(loaded.totalCount, 0);
    });

    test('Missing pagination uses result count', () async {
      repository.searchResponse = {
        'results': [
          {'id': 1},
          {'id': 2},
          {'id': 3},
        ],
      };

      final state = await loadCategory();

      final loaded = state as FiltersLoaded;

      expect(loaded.totalCount, 3);
    });
  });

  // ==========================================================
  // 4. ERROR HANDLING
  // ==========================================================

  group('SearchBloc — initialization failures', () {
    test('Filter failure produces SearchError', () async {
      repository.filtersError = Exception(
        'Metadata unavailable',
      );

      final state = await loadCategory();

      expect(state, isA<SearchError>());
      expect(repository.filtersCalls, 1);
      expect(repository.searchCalls, 0);
    });

    test('Search failure produces SearchError', () async {
      repository.searchError = Exception(
        'Search unavailable',
      );

      final state = await loadCategory();

      expect(state, isA<SearchError>());
      expect(repository.filtersCalls, 1);
      expect(repository.searchCalls, 1);
    });

    test('Search recovers after temporary failure', () async {
      repository.searchError = Exception(
        'Temporary failure',
      );

      final failed = await loadCategory();

      expect(failed, isA<SearchError>());

      repository.searchError = null;

      final recovered = await loadCategory();

      expect(recovered, isA<FiltersLoaded>());
      expect(repository.searchCalls, 2);
    });
  });
}
