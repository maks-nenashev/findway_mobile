import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/search/domain/repositories/search_repository.dart';

// ============================================================
// FINDWAY — ISOLATED SEARCH REPOSITORY
// ============================================================

class FakeSearchRepository extends Fake implements SearchRepository {
  int filtersCalls = 0;
  int searchCalls = 0;

  String? lastFiltersCategory;
  String? lastFiltersLocale;

  String? lastSearchCategory;
  String? lastSearchLocale;

  Map<String, dynamic>? lastSearchFilters;

  Object? filtersError;
  Object? searchError;

  Map<String, dynamic> filtersResponse = {
    'filters': <dynamic>[],
    'translations': <String, dynamic>{
      'search.title': 'Wyszukiwanie',
      'locale_code': 'pl',
    },
  };

  Map<String, dynamic> searchResponse = {
    'results': [
      {'id': 101, 'title': 'Test record 1'},
      {'id': 102, 'title': 'Test record 2'},
    ],
    'pagination': {
      'page': 1,
      'last_page': 5,
      'total': 10,
    },
  };

  // ==========================================================
  // FILTER METADATA
  // ==========================================================

  @override
  Future<Map<String, dynamic>> getFiltersData({
    required String category,
    required String locale,
  }) async {
    filtersCalls++;

    lastFiltersCategory = category;
    lastFiltersLocale = locale;

    if (filtersError != null) {
      throw filtersError!;
    }

    return filtersResponse;
  }

  // ==========================================================
  // SEARCH REQUEST
  // ==========================================================

  @override
  Future<Map<String, dynamic>> search({
    required String category,
    required Map<String, dynamic> filters,
    required String locale,
  }) async {
    searchCalls++;

    lastSearchCategory = category;
    lastSearchLocale = locale;

    // Сохраняем независимую копию параметров запроса.
    lastSearchFilters = Map<String, dynamic>.from(filters);

    if (searchError != null) {
      throw searchError!;
    }

    return searchResponse;
  }
}
