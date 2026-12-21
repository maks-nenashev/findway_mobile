import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/search/data/datasources/search_remote_data_source.dart';
import 'package:findway_mobile/features/search/data/models/filter_model.dart';
import 'package:findway_mobile/features/search/data/models/post_detail_model.dart';

void main() {
  late Dio dio;
  late SearchRemoteDataSourceImpl source;

  late List<RequestOptions> requests;
  late Map<String, dynamic> responses;
  late Map<String, int> statuses;
  late Set<String> failures;

  // ==========================================================================
  // ISOLATED HTTP ENVIRONMENT
  // ==========================================================================

  setUp(() {
    requests = [];
    statuses = {};
    failures = {};

    responses = {
      '/api/v1/filters': {
        'filters': [
          {
            'id': 'country',
            'type': 'select',
            'label': 'Country',
            'options': [
              {'id': 1, 'label': 'Poland'},
            ],
          },
        ],
        'translations': {
          'search.title': 'Search',
          'shared.key': 'Base',
        },
      },
      '/api/v1/search/new_meta': {
        'translations': {
          'search.button': 'Find',
          'shared.key': 'Metadata',
        },
      },
      '/api/v1/search': {
        'results': [
          {'id': 101, 'title': 'Record'},
        ],
        'pagination': {
          'page': 1,
          'last_page': 5,
          'total': 100,
        },
      },
      '/api/v1/search/101': {
        'record': {
          'id': 101,
          'title': 'Record',
          'category': 'people',
          'lat': 51.7592,
          'lng': 19.456,
        },
        'translations': {
          'post.title': 'Details',
        },
      },
    };

    dio = Dio(
      BaseOptions(
        baseUrl: 'https://findway.test',
      ),
    );

    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);

          if (failures.contains(options.path)) {
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.connectionError,
                error: 'Simulated network failure',
              ),
            );

            return;
          }

          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: statuses[options.path] ?? 200,
              data: responses[options.path],
            ),
          );
        },
      ),
    );

    source = SearchRemoteDataSourceImpl(client: dio);
  });

  tearDown(() {
    dio.close(force: true);
  });

  RequestOptions requestFor(String path) {
    return requests.singleWhere(
      (request) => request.path == path,
    );
  }

  Future<Map<String, dynamic>> loadFilters({
    String category = 'people',
    String locale = 'pl',
  }) {
    return source.getFiltersData(
      category: category,
      locale: locale,
    );
  }

  Future<dynamic> search({
    Map<String, dynamic> filters = const {},
    String category = 'people',
    String locale = 'pl',
  }) {
    return source.search(
      category: category,
      filters: filters,
      locale: locale,
    );
  }

  Future<Map<String, dynamic>> loadDetails() {
    return source.getPostDetails(
      id: 101,
      category: 'people',
      locale: 'pl',
    );
  }

  // ==========================================================================
  // FILTER METADATA — HTTP CONTRACT
  // ==========================================================================

  group('Remote filters — HTTP contract', () {
    test('Requests filters and metadata endpoints', () async {
      await loadFilters();

      expect(requests, hasLength(2));

      expect(requestFor('/api/v1/filters').method, 'GET');

      expect(
        requestFor('/api/v1/search/new_meta').method,
        'GET',
      );
    });

    test('Category reaches both requests', () async {
      await loadFilters(category: 'animals');

      for (final request in requests) {
        expect(request.queryParameters['category'], 'animals');
      }
    });

    test('Locale reaches both requests', () async {
      await loadFilters(locale: 'uk');

      for (final request in requests) {
        expect(request.queryParameters['locale'], 'uk');
      }
    });

    test('Filters are converted to FilterModel', () async {
      final result = await loadFilters();

      final filters = result['filters'] as List;

      expect(filters, hasLength(1));
      expect(filters.single, isA<FilterModel>());

      final filter = filters.single as FilterModel;

      expect(filter.id, 'country');
      expect(filter.options!.single.id, 1);
    });

    test('Translations from both endpoints are merged', () async {
      final result = await loadFilters();

      expect(result['translations'], {
        'search.title': 'Search',
        'search.button': 'Find',
        'shared.key': 'Metadata',
      });
    });

    test('Metadata network failure preserves base translations', () async {
      failures.add('/api/v1/search/new_meta');

      final result = await loadFilters();

      expect(result['filters'], hasLength(1));

      expect(result['translations'], {
        'search.title': 'Search',
        'shared.key': 'Base',
      });
    });

    test('Main filters network failure is propagated', () async {
      failures.add('/api/v1/filters');

      await expectLater(
        loadFilters(),
        throwsA(isA<DioException>()),
      );
    });

    test('Missing filters produce an empty collection', () async {
      responses['/api/v1/filters'] = {
        'translations': {},
      };

      final result = await loadFilters();

      expect(result['filters'], isEmpty);
    });

    test('Unexpected root response is rejected', () async {
      responses['/api/v1/filters'] = [];

      await expectLater(
        loadFilters(),
        throwsA(isA<Exception>()),
      );
    });
  });

  // ==========================================================================
  // SEARCH — RANSACK AND POSTGIS PARAMETERS
  // ==========================================================================

  group('Remote search — request contract', () {
    test('Uses correct HTTP method and endpoint', () async {
      await search();

      final request = requestFor('/api/v1/search');

      expect(request.method, 'GET');
      expect(request.queryParameters['category'], 'people');
      expect(request.queryParameters['locale'], 'pl');
    });

    test('Ransack parameters are preserved', () async {
      await search(filters: {
        'q[choice_id_eq]': 1,
        'q[local_id_eq]': 25,
        'q[title_cont]': 'test',
      });

      final query = requestFor(
        '/api/v1/search',
      ).queryParameters;

      expect(query['q[choice_id_eq]'], 1);
      expect(query['q[local_id_eq]'], 25);
      expect(query['q[title_cont]'], 'test');
    });

    test('Geographic parameters are preserved', () async {
      await search(filters: {
        'search_lat': 51.7592,
        'search_lng': 19.456,
        'radius_km': 50,
      });

      final query = requestFor(
        '/api/v1/search',
      ).queryParameters;

      expect(query['search_lat'], 51.7592);
      expect(query['search_lng'], 19.456);
      expect(query['radius_km'], 50);
    });

    test('Zero and false values remain valid', () async {
      await search(filters: {
        'search_lat': 0,
        'search_lng': 0,
        'verified': false,
      });

      final query = requestFor(
        '/api/v1/search',
      ).queryParameters;

      expect(query['search_lat'], 0);
      expect(query['search_lng'], 0);
      expect(query['verified'], isFalse);
    });

    test('Pagination request is preserved', () async {
      await search(filters: {'page': 5});

      expect(
        requestFor('/api/v1/search').queryParameters['page'],
        5,
      );
    });

    test('Legacy sort format is converted', () async {
      await search(filters: {
        'sort': 'created_at_desc',
      });

      final query = requestFor(
        '/api/v1/search',
      ).queryParameters;

      expect(query['sort_by'], 'created_at');
      expect(query['order'], 'desc');
    });

    test('Explicit sorting parameters remain supported', () async {
      await search(filters: {
        'sort_by': 'distance',
        'order': 'asc',
      });

      final query = requestFor(
        '/api/v1/search',
      ).queryParameters;

      expect(query['sort_by'], 'distance');
      expect(query['order'], 'asc');
    });

    test('Request preparation does not mutate input filters', () async {
      final filters = <String, dynamic>{
        'sort': 'created_at_desc',
        'page': 3,
      };

      await search(filters: filters);

      expect(filters, {
        'sort': 'created_at_desc',
        'page': 3,
      });
    });

    test('Search response preserves Pagy metadata', () async {
      final result = await search();

      expect(result['results'], hasLength(1));
      expect(result['pagination']['page'], 1);
      expect(result['pagination']['last_page'], 5);
      expect(result['pagination']['total'], 100);
    });

    test('Search network failure is propagated', () async {
      failures.add('/api/v1/search');

      await expectLater(
        search(),
        throwsA(isA<DioException>()),
      );
    });
  });

  // ==========================================================================
  // POST DETAILS — HTTP AND DESERIALIZATION
  // ==========================================================================

  group('Remote details — response contract', () {
    test('Uses correct details endpoint', () async {
      await loadDetails();

      final request = requestFor('/api/v1/search/101');

      expect(request.method, 'GET');
      expect(request.queryParameters['category'], 'people');
      expect(request.queryParameters['locale'], 'pl');
    });

    test('Response is converted to PostDetailModel', () async {
      final result = await loadDetails();

      expect(result['record'], isA<PostDetailModel>());

      final record = result['record'] as PostDetailModel;

      expect(record.id, 101);
      expect(record.title, 'Record');
      expect(record.lat, 51.7592);
      expect(record.lng, 19.456);
    });

    test('Details translations are preserved', () async {
      final result = await loadDetails();

      expect(result['translations'], {
        'post.title': 'Details',
      });
    });

    test('Missing translations use an empty map', () async {
      responses['/api/v1/search/101'] = {
        'record': {'id': 101},
      };

      final result = await loadDetails();

      expect(result['translations'], isEmpty);
    });

    test('Missing record is rejected', () async {
      responses['/api/v1/search/101'] = {
        'translations': {},
      };

      await expectLater(
        loadDetails(),
        throwsA(isA<Exception>()),
      );
    });

    test('HTTP 404 details response is rejected', () async {
      statuses['/api/v1/search/101'] = 404;

      responses['/api/v1/search/101'] = {
        'error': 'Record not found',
      };

      await expectLater(
        loadDetails(),
        throwsA(
          predicate(
            (error) => error.toString().contains('Record not found'),
          ),
        ),
      );
    });
  });

  // ==========================================================================
  // RESILIENCE — REQUEST AND RESPONSE INTEGRITY
  // ==========================================================================

  group('Remote source — integrity diagnostics', () {
    test('Filters cannot override the explicit category', () async {
      await search(
        category: 'animals',
        filters: {'category': 'people'},
      );

      expect(
        requestFor('/api/v1/search').queryParameters['category'],
        'animals',
      );
    });

    test('Filters cannot override the explicit locale', () async {
      await search(
        locale: 'pl',
        filters: {'locale': 'en'},
      );

      expect(
        requestFor('/api/v1/search').queryParameters['locale'],
        'pl',
      );
    });

    test('HTTP 401 search response must not be successful', () async {
      statuses['/api/v1/search'] = 401;

      responses['/api/v1/search'] = {
        'error': 'Unauthorized',
      };

      await expectLater(
        search(),
        throwsA(isA<Exception>()),
      );
    });

    test('HTTP 404 search response must not be successful', () async {
      statuses['/api/v1/search'] = 404;

      responses['/api/v1/search'] = {
        'error': 'Not found',
      };

      await expectLater(
        search(),
        throwsA(isA<Exception>()),
      );
    });

    test('HTTP 403 filters response must not be successful', () async {
      statuses['/api/v1/filters'] = 403;

      responses['/api/v1/filters'] = {
        'error': 'Forbidden',
      };

      await expectLater(
        loadFilters(),
        throwsA(isA<Exception>()),
      );
    });
  });
}
