import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:findway_mobile/injection_container.dart' as di;

import 'package:findway_mobile/features/search/presentation/bloc/search_bloc.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_event.dart';
import 'package:findway_mobile/features/search/presentation/bloc/search_state.dart';

import 'fake_search_repository.dart';

// ============================================================
// FINDWAY — MULTILINGUAL SEARCH REGRESSION TESTS
// ============================================================

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeSearchRepository repository;
  late di.LocaleRepository localeRepository;
  late SharedPreferences prefs;
  late SearchBloc bloc;

  const timeout = Duration(seconds: 3);

  setUp(() async {
    await di.sl.reset();

    SharedPreferences.setMockInitialValues({
      'locale': 'pl',
    });

    prefs = await SharedPreferences.getInstance();

    localeRepository = di.LocaleRepository(prefs);

    di.sl.registerSingleton<SharedPreferences>(prefs);
    di.sl.registerSingleton<di.LocaleRepository>(
      localeRepository,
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
  // HELPERS
  // ==========================================================

  Future<FiltersLoaded> loadLocale(
    String locale, {
    String category = 'people',
    Map<String, dynamic>? translations,
  }) async {
    repository.filtersResponse = {
      'filters': <dynamic>[],
      'translations': translations ??
          <String, dynamic>{
            'locale_code': locale,
            'search.title': 'Search $locale',
          },
    };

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

    final state = await completed;

    expect(state, isA<FiltersLoaded>());

    return state as FiltersLoaded;
  }

  // ==========================================================
  // 1. ALL SUPPORTED LOCALES
  // ==========================================================

  group('SearchBloc — supported locales', () {
    const locales = [
      'en',
      'uk',
      'pl',
      'nl',
      'de',
      'fr',
      'it',
      'es',
      'pt',
      'cs',
      'sk',
      'ro',
      'be_nl',
      'be_fr',
      'be_de',
      'ca',
      'us',
      'mx',
    ];

    for (final locale in locales) {
      test('Locale consistency: $locale', () async {
        final state = await loadLocale(locale);

        expect(state.currentLocale, locale);
        expect(bloc.currentLocale, locale);

        expect(repository.lastFiltersLocale, locale);
        expect(repository.lastSearchLocale, locale);

        expect(
          localeRepository.getCachedLocale(),
          locale,
        );

        expect(
          prefs.getString('locale'),
          locale,
        );
      });
    }
  });

  // ==========================================================
  // 2. BELGIAN REGIONAL LOCALES
  // ==========================================================

  group('SearchBloc — Belgian locale preservation', () {
    for (final locale in ['be_fr', 'be_nl', 'be_de']) {
      test('Backend short code preserves $locale', () async {
        final state = await loadLocale(
          locale,
          translations: {
            'locale_code': 'be',
            'search.title': 'Regional search',
          },
        );

        expect(state.currentLocale, locale);
        expect(bloc.currentLocale, locale);
        expect(repository.lastSearchLocale, locale);

        expect(
          localeRepository.getCachedLocale(),
          locale,
        );
      });
    }
  });

  // ==========================================================
  // 3. TRANSLATION CACHE
  // ==========================================================

  group('SearchBloc — translation cache', () {
    test('Rails translations are cached', () async {
      await loadLocale(
        'uk',
        translations: {
          'search.title': 'Пошук',
          'locale_code': 'uk',
        },
      );

      await pumpEventQueue();

      final cached = localeRepository.getCachedTranslations('uk');

      expect(cached['search.title'], 'Пошук');
      expect(cached['locale_code'], 'uk');
    });

    test('Different locales use independent caches', () async {
      await loadLocale(
        'pl',
        translations: {
          'search.title': 'Wyszukiwanie',
        },
      );

      await loadLocale(
        'uk',
        translations: {
          'search.title': 'Пошук',
        },
      );

      await pumpEventQueue();

      final polish = localeRepository.getCachedTranslations('pl');

      final ukrainian = localeRepository.getCachedTranslations('uk');

      expect(polish['search.title'], 'Wyszukiwanie');
      expect(ukrainian['search.title'], 'Пошук');
    });

    test('Cached translations survive empty Rails response', () async {
      await localeRepository.setCachedTranslations(
        'de',
        {
          'search.title': 'Suche',
        },
      );

      final state = await loadLocale(
        'de',
        translations: <String, dynamic>{},
      );

      expect(state.currentLocale, 'de');
      expect(state.uiTranslations['search.title'], 'Suche');
    });

    test('Same locale merges partial translations', () async {
      await loadLocale(
        'pl',
        translations: {
          'search.title': 'Wyszukiwanie',
          'search.button': 'Szukaj',
        },
      );

      final state = await loadLocale(
        'pl',
        translations: {
          'search.title': 'Nowe wyszukiwanie',
        },
      );

      expect(
        state.uiTranslations['search.title'],
        'Nowe wyszukiwanie',
      );

      expect(
        state.uiTranslations['search.button'],
        'Szukaj',
      );
    });

    test('New locale replaces previous translations', () async {
      await loadLocale(
        'pl',
        translations: {
          'polish.only': 'Polski',
        },
      );

      final state = await loadLocale(
        'uk',
        translations: {
          'ukrainian.only': 'Українська',
        },
      );

      expect(
        state.uiTranslations.containsKey('polish.only'),
        isFalse,
      );

      expect(
        state.uiTranslations['ukrainian.only'],
        'Українська',
      );
    });

    test('Corrupted translation cache returns empty map', () {
      return prefs
          .setString(
        'ui_translations_pl',
        '{invalid-json',
      )
          .then((_) {
        final cached = localeRepository.getCachedTranslations('pl');

        expect(cached, isEmpty);
      });
    });
  });

  // ==========================================================
  // 4. CHANGE LOCALE EVENT
  // ==========================================================

  group('SearchBloc — locale switching', () {
    test('ChangeLocale preserves active category', () async {
      await loadLocale(
        'pl',
        category: 'animals',
      );

      repository.filtersResponse = {
        'filters': <dynamic>[],
        'translations': <String, dynamic>{
          'locale_code': 'de',
        },
      };

      final completed = bloc.stream
          .firstWhere((state) => state is FiltersLoaded)
          .timeout(timeout);

      bloc.add(const ChangeLocale('de'));

      final state = await completed as FiltersLoaded;

      expect(state.currentLocale, 'de');
      expect(state.currentCategory, 'animals');
      expect(bloc.activeCategory, 'animals');
      expect(repository.lastSearchCategory, 'animals');
    });

    test('Empty locale preserves current language', () async {
      await loadLocale('uk');

      final state = await loadLocale('');

      expect(state.currentLocale, 'uk');
      expect(repository.lastSearchLocale, 'uk');
    });
  });

  // ==========================================================
  // 5. LOCALE CONSISTENCY REGRESSION TESTS
  // ==========================================================

  group('SearchBloc — locale normalization', () {
    test('Legacy cz is normalized to cs across all layers', () async {
      final state = await loadLocale('cz');

      expect(localeRepository.getCachedLocale(), 'cs');

      expect(
        state.currentLocale,
        'cs',
        reason: 'SearchBloc must use normalized Czech locale',
      );

      expect(repository.lastFiltersLocale, 'cs');
      expect(repository.lastSearchLocale, 'cs');
    });

    test('Unsupported locale falls back to English', () async {
      final state = await loadLocale('xx_invalid');

      expect(localeRepository.getCachedLocale(), 'en');

      expect(
        state.currentLocale,
        'en',
        reason: 'SearchBloc and LocaleRepository disagree',
      );

      expect(repository.lastSearchLocale, 'en');
    });

    test('Uppercase locale is normalized consistently', () async {
      final state = await loadLocale('PL');

      expect(localeRepository.getCachedLocale(), 'pl');
      expect(state.currentLocale, 'pl');
      expect(repository.lastSearchLocale, 'pl');
    });
  });

  // ==========================================================
  // 6. LANGUAGE ISOLATION
  // ==========================================================

  group('SearchBloc — language isolation', () {
    test('Empty new locale must not retain old language', () async {
      await loadLocale(
        'pl',
        translations: {
          'search.title': 'Wyszukiwanie',
        },
      );

      final state = await loadLocale(
        'uk',
        translations: <String, dynamic>{},
      );

      expect(state.currentLocale, 'uk');

      expect(
        state.uiTranslations['search.title'],
        isNot('Wyszukiwanie'),
        reason: 'Previous locale leaked into new locale',
      );
    });
  });
}
