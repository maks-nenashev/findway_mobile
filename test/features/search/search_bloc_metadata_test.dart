import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:findway_mobile/injection_container.dart' as di;

import 'package:findway_mobile/features/search/presentation/bloc/search_bloc.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_event.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_state.dart';

import 'fake_search_repository.dart';

// ============================================================
// FINDWAY — CONTROLLED METADATA REQUEST
// ============================================================

class PendingMetadata {
  final String category;
  final String locale;

  final response = Completer<Map<String, dynamic>>();

  PendingMetadata({
    required this.category,
    required this.locale,
  });

  void succeed() {
    response.complete({
      'filters': <dynamic>[],
      'translations': <String, dynamic>{
        'locale_code': locale,
        'search.title': 'Search $category',
      },
    });
  }

  void fail() {
    response.completeError(
      Exception('Metadata unavailable'),
    );
  }
}

// ============================================================
// CONTROLLED METADATA REPOSITORY
// ============================================================

class MetadataRepository extends FakeSearchRepository {
  final pending = <PendingMetadata>[];

  final started = StreamController<PendingMetadata>.broadcast();

  final searchedCategories = <String>[];
  final searchedLocales = <String>[];

  @override
  Future<Map<String, dynamic>> getFiltersData({
    required String category,
    required String locale,
  }) async {
    filtersCalls++;

    final request = PendingMetadata(
      category: category,
      locale: locale,
    );

    pending.add(request);
    started.add(request);

    return request.response.future;
  }

  @override
  Future<Map<String, dynamic>> search({
    required String category,
    required Map<String, dynamic> filters,
    required String locale,
  }) async {
    searchedCategories.add(category);
    searchedLocales.add(locale);

    return super.search(
      category: category,
      filters: filters,
      locale: locale,
    );
  }
}

// ============================================================
// METADATA SYNCHRONIZATION TESTS
// ============================================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MetadataRepository repository;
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

    repository = MetadataRepository();

    bloc = SearchBloc(
      repository: repository,
      initialLocale: 'pl',
    );
  });

  tearDown(() async {
    for (final request in repository.pending) {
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

  Future<PendingMetadata> startMetadata(
    String category, {
    String locale = 'pl',
  }) async {
    final started = repository.started.stream.first.timeout(timeout);

    bloc.add(
      LoadFilters(
        category: category,
        locale: locale,
      ),
    );

    return started;
  }

  Future<SearchState> waitForResult() {
    return bloc.stream
        .firstWhere(
          (state) =>
              state is SearchSuccess ||
              state is FiltersLoaded ||
              state is SearchError,
        )
        .timeout(timeout);
  }

  // ==========================================================
  // 1. BASIC METADATA LIFECYCLE
  // ==========================================================

  test('Search waits for metadata completion', () async {
    final metadata = await startMetadata('people');

    await pumpEventQueue();

    expect(repository.filtersCalls, 1);
    expect(repository.searchCalls, 0);
    expect(bloc.state, isA<SearchLoading>());

    final result = waitForResult();

    metadata.succeed();

    expect(await result, isA<FiltersLoaded>());
    expect(repository.searchCalls, 1);
  });

  // ==========================================================
  // 2. SEARCH WHILE METADATA IS PENDING
  // ==========================================================

  test('PerformSearch waits for category metadata', () async {
    final metadata = await startMetadata('animals');

    bloc.add(const PerformSearch());

    await pumpEventQueue();

    expect(repository.searchCalls, 0);

    final result = waitForResult();

    metadata.succeed();

    expect(await result, isA<SearchSuccess>());

    expect(repository.searchCalls, 1);
    expect(repository.lastSearchCategory, 'animals');
  });

  // ==========================================================
  // 3. PAGINATION WHILE METADATA IS PENDING
  // ==========================================================

  test('ChangePage waits for metadata', () async {
    final metadata = await startMetadata('things');

    bloc.add(const ChangePage(3));

    await pumpEventQueue();

    expect(repository.searchCalls, 0);

    final result = waitForResult();

    metadata.succeed();

    expect(await result, isA<SearchSuccess>());

    expect(repository.searchCalls, 1);
    expect(repository.lastSearchCategory, 'things');
    expect(repository.lastSearchFilters!['page'], 3);
  });

  // ==========================================================
  // 4. MULTIPLE WAITING SEARCHES
  // ==========================================================

  test('Only latest waiting search is executed', () async {
    final metadata = await startMetadata('people');

    bloc.add(const PerformSearch());
    bloc.add(const PerformSearch());
    bloc.add(const PerformSearch());

    await pumpEventQueue();

    expect(repository.searchCalls, 0);

    final result = waitForResult();

    metadata.succeed();

    expect(await result, isA<SearchSuccess>());

    await pumpEventQueue();

    expect(repository.searchCalls, 1);
  });

  // ==========================================================
  // 5. MULTIPLE WAITING PAGES
  // ==========================================================

  test('Latest waiting page wins', () async {
    final metadata = await startMetadata('animals');

    bloc.add(const ChangePage(2));
    bloc.add(const ChangePage(3));
    bloc.add(const ChangePage(4));

    await pumpEventQueue();

    expect(repository.searchCalls, 0);

    final result = waitForResult();

    metadata.succeed();

    expect(await result, isA<SearchSuccess>());

    await pumpEventQueue();

    expect(repository.searchCalls, 1);
    expect(repository.lastSearchFilters!['page'], 4);
  });

  // ==========================================================
  // 6. METADATA FAILURE
  // ==========================================================

  test('Metadata failure releases waiting searches', () async {
    final metadata = await startMetadata('people');

    bloc.add(const PerformSearch());

    await pumpEventQueue();

    final result = waitForResult();

    metadata.fail();

    expect(await result, isA<SearchError>());

    await pumpEventQueue();

    expect(repository.searchCalls, 0);
    expect(bloc.state, isA<SearchError>());
  });

  // ==========================================================
  // 7. RECOVERY AFTER FAILURE
  // ==========================================================

  test('Metadata loading recovers after failure', () async {
    final first = await startMetadata('people');

    final failed = waitForResult();

    first.fail();

    expect(await failed, isA<SearchError>());

    final second = await startMetadata('animals');

    final recovered = waitForResult();

    second.succeed();

    expect(await recovered, isA<FiltersLoaded>());

    expect(repository.filtersCalls, 2);
    expect(repository.searchCalls, 1);
    expect(repository.lastSearchCategory, 'animals');
  });

  // ==========================================================
  // 8. CATEGORY REPLACEMENT
  // ==========================================================

  test('Old metadata cannot overwrite new category', () async {
    final first = await startMetadata('people');

    final second = await startMetadata('animals');

    final result = waitForResult();

    second.succeed();

    expect(await result, isA<FiltersLoaded>());

    first.succeed();

    await pumpEventQueue();

    expect(bloc.activeCategory, 'animals');
    expect(repository.searchCalls, 1);

    expect(
      repository.searchedCategories,
      ['animals'],
    );
  });

  // ==========================================================
  // 9. STALE METADATA ERROR
  // ==========================================================

  test('Late metadata error is ignored', () async {
    final first = await startMetadata('people');

    final second = await startMetadata('things');

    final result = waitForResult();

    second.succeed();

    expect(await result, isA<FiltersLoaded>());

    first.fail();

    await pumpEventQueue();

    expect(bloc.state, isA<FiltersLoaded>());
    expect(bloc.activeCategory, 'things');
    expect(repository.searchCalls, 1);
  });

  // ==========================================================
  // 10. OLD WAITING SEARCH INVALIDATION
  // ==========================================================

  test('Waiting search cannot use superseded metadata', () async {
    final first = await startMetadata('people');

    bloc.add(const PerformSearch());

    await pumpEventQueue();

    final second = await startMetadata('animals');

    final result = waitForResult();

    second.succeed();

    expect(await result, isA<FiltersLoaded>());

    first.succeed();

    await pumpEventQueue();

    expect(repository.searchCalls, 1);

    expect(
      repository.searchedCategories,
      ['animals'],
    );
  });

  // ==========================================================
  // 11. LOCALE SYNCHRONIZATION
  // ==========================================================

  test('Waiting search uses the new locale', () async {
    final metadata = await startMetadata(
      'animals',
      locale: 'uk',
    );

    bloc.add(const PerformSearch());

    await pumpEventQueue();

    expect(repository.searchCalls, 0);

    final result = waitForResult();

    metadata.succeed();

    expect(await result, isA<SearchSuccess>());

    expect(repository.lastSearchLocale, 'uk');
    expect(bloc.currentLocale, 'uk');
  });

  // ==========================================================
  // 12. GEOGRAPHIC SEARCH SYNCHRONIZATION
  // ==========================================================

  test('Geo search waits for metadata', () async {
    final metadata = await startMetadata('people');

    bloc.add(
      const SearchFilterChanged(
        lat: 51.7592,
        lng: 19.4560,
        radiusKm: 25,
      ),
    );

    await pumpEventQueue();

    expect(repository.searchCalls, 0);

    final result = waitForResult();

    metadata.succeed();

    expect(await result, isA<SearchSuccess>());

    expect(repository.lastSearchFilters!['search_lat'], 51.7592);
    expect(repository.lastSearchFilters!['search_lng'], 19.4560);
    expect(repository.lastSearchFilters!['radius_km'], 25);

    expect(repository.searchCalls, 1);
  });
}
