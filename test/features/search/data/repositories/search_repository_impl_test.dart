import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/search/data/datasources/search_remote_data_source.dart';
import 'package:findway_mobile/features/search/data/models/filter_model.dart';
import 'package:findway_mobile/features/search/data/models/post_detail_model.dart';
import 'package:findway_mobile/features/search/data/repositories/search_repository_impl.dart';

// =============================================================================
// ISOLATED REMOTE DATA SOURCE
// =============================================================================

class FakeRemoteDataSource extends Fake implements SearchRemoteDataSource {
  int calls = 0;
  String? method;

  Map<String, dynamic> arguments = {};

  dynamic response;
  Object? failure;

  void record(
    String name,
    Map<String, dynamic> params,
  ) {
    calls++;
    method = name;
    arguments = params;

    final error = failure;

    if (error != null) {
      throw error;
    }
  }

  @override
  Future<Map<String, dynamic>> getFiltersData({
    required String category,
    required String locale,
  }) async {
    record('getFiltersData', {
      'category': category,
      'locale': locale,
    });

    return response as Map<String, dynamic>;
  }

  @override
  Future<dynamic> search({
    required String category,
    required Map<String, dynamic> filters,
    required String locale,
  }) async {
    record('search', {
      'category': category,
      'filters': filters,
      'locale': locale,
    });

    return response;
  }

  @override
  Future<Map<String, dynamic>> getPostDetails({
    required int id,
    required String category,
    required String locale,
  }) async {
    record('getPostDetails', {
      'id': id,
      'category': category,
      'locale': locale,
    });

    return response as Map<String, dynamic>;
  }

  @override
  Future<Map<String, dynamic>> createPost({
    required String category,
    required String title,
    required String text,
    required int localId,
    required int choiceId,
    int? catId,
    double? latitude,
    double? longitude,
    String? address,
    Map<String, dynamic>? animalMetadata,
    Map<String, dynamic>? thingMetadata,
    required String locale,
    required List<String> imagePaths,
  }) async {
    record('createPost', {
      'category': category,
      'title': title,
      'text': text,
      'localId': localId,
      'choiceId': choiceId,
      'catId': catId,
      'latitude': latitude,
      'longitude': longitude,
      'address': address,
      'animalMetadata': animalMetadata,
      'thingMetadata': thingMetadata,
      'locale': locale,
      'imagePaths': imagePaths,
    });

    return response as Map<String, dynamic>;
  }

  @override
  Future<void> updatePost({
    required int postId,
    required String category,
    required String title,
    required String text,
    required int localId,
    required int choiceId,
    int? catId,
    double? latitude,
    double? longitude,
    String? address,
    Map<String, dynamic>? animalMetadata,
    Map<String, dynamic>? thingMetadata,
    required String locale,
    required List<String> existingImages,
    required List<String> newImagePaths,
  }) async {
    record('updatePost', {
      'postId': postId,
      'category': category,
      'title': title,
      'text': text,
      'localId': localId,
      'choiceId': choiceId,
      'catId': catId,
      'latitude': latitude,
      'longitude': longitude,
      'address': address,
      'animalMetadata': animalMetadata,
      'thingMetadata': thingMetadata,
      'locale': locale,
      'existingImages': existingImages,
      'newImagePaths': newImagePaths,
    });
  }

  @override
  Future<void> deletePost(
    int postId,
    String category,
  ) async {
    record('deletePost', {
      'postId': postId,
      'category': category,
    });
  }
}

// =============================================================================
// REPOSITORY REGRESSION TESTS
// =============================================================================

void main() {
  late FakeRemoteDataSource remote;
  late SearchRepositoryImpl repository;

  setUp(() {
    remote = FakeRemoteDataSource();

    repository = SearchRepositoryImpl(
      remoteDataSource: remote,
    );
  });

  // ==========================================================================
  // FILTER METADATA
  // ==========================================================================

  group('Repository — filter contract', () {
    test('Preserves models, translations and request context', () async {
      final filters = <FilterModel>[
        FilterModel(
          id: 'country',
          type: 'select',
          label: 'Country',
        ),
      ];

      final translations = <String, dynamic>{
        'search.title': 'Wyszukiwanie',
      };

      remote.response = {
        'filters': filters,
        'translations': translations,
      };

      final result = await repository.getFiltersData(
        category: 'animals',
        locale: 'pl',
      );

      expect(remote.calls, 1);
      expect(remote.method, 'getFiltersData');

      expect(remote.arguments, {
        'category': 'animals',
        'locale': 'pl',
      });

      expect(result['filters'], same(filters));
      expect(result['translations'], same(translations));
    });
  });

  // ==========================================================================
  // SEARCH AND PAGY PAGINATION
  // ==========================================================================

  group('Repository — search contract', () {
    test('Preserves filters and complete Rails search response', () async {
      final filters = <String, dynamic>{
        'page': 3,
        'q[choice_id_eq]': 1,
        'search_lat': 51.7592,
        'search_lng': 19.456,
        'radius_km': 25,
      };

      remote.response = {
        'results': [
          {'id': 101},
        ],
        'pagination': {
          'page': 3,
          'last_page': 10,
          'total': 100,
        },
        'custom_metadata': 'preserved',
      };

      final result = await repository.search(
        category: 'people',
        filters: filters,
        locale: 'uk',
      );

      expect(remote.calls, 1);
      expect(remote.arguments['category'], 'people');
      expect(remote.arguments['locale'], 'uk');
      expect(remote.arguments['filters'], same(filters));

      expect(result, same(remote.response));
      expect(result['pagination']['page'], 3);
      expect(result['pagination']['total'], 100);
      expect(result['custom_metadata'], 'preserved');
    });
  });

  // ==========================================================================
  // POST DETAILS
  // ==========================================================================

  group('Repository — post details contract', () {
    test('Preserves parsed model and translations', () async {
      final record = PostDetailModel.fromJson({
        'id': 101,
        'title': 'Record',
        'category': 'things',
      });

      remote.response = {
        'record': record,
        'translations': <String, dynamic>{
          'post.title': 'Details',
        },
      };

      final result = await repository.getPostDetails(
        id: 101,
        category: 'things',
        locale: 'de',
      );

      expect(remote.calls, 1);

      expect(remote.arguments, {
        'id': 101,
        'category': 'things',
        'locale': 'de',
      });

      expect(result['record'], same(record));

      expect(result['translations'], {
        'post.title': 'Details',
      });
    });
  });

  // ==========================================================================
  // CREATE POST
  // ==========================================================================

  group('Repository — create contract', () {
    test('Forwards all creation parameters unchanged', () async {
      remote.response = {'id': 101};

      final result = await repository.createPost(
        category: 'things',
        title: 'Title',
        text: 'Description',
        localId: 25,
        choiceId: 1,
        catId: 7,
        latitude: 51.7592,
        longitude: 19.456,
        address: 'Lodz',
        animalMetadata: {'chip_number': '001'},
        thingMetadata: {'serial_number': 'SN001'},
        locale: 'pl',
        imagePaths: ['first.jpg', 'second.jpg'],
      );

      expect(remote.calls, 1);
      expect(remote.method, 'createPost');

      expect(remote.arguments, {
        'category': 'things',
        'title': 'Title',
        'text': 'Description',
        'localId': 25,
        'choiceId': 1,
        'catId': 7,
        'latitude': 51.7592,
        'longitude': 19.456,
        'address': 'Lodz',
        'animalMetadata': {'chip_number': '001'},
        'thingMetadata': {'serial_number': 'SN001'},
        'locale': 'pl',
        'imagePaths': ['first.jpg', 'second.jpg'],
      });

      expect(result, same(remote.response));
    });

    test('Absent optional creation parameters remain null', () async {
      remote.response = {'id': 101};

      await repository.createPost(
        category: 'people',
        title: 'Title',
        text: 'Description',
        localId: 25,
        choiceId: 1,
        locale: 'pl',
        imagePaths: [],
      );

      for (final key in [
        'catId',
        'latitude',
        'longitude',
        'address',
        'animalMetadata',
        'thingMetadata',
      ]) {
        expect(remote.arguments[key], isNull);
      }

      expect(remote.arguments['imagePaths'], isEmpty);
    });
  });

  // ==========================================================================
  // UPDATE POST
  // ==========================================================================

  group('Repository — update contract', () {
    test('Forwards all update parameters unchanged', () async {
      await repository.updatePost(
        postId: 101,
        category: 'animals',
        title: 'Updated',
        text: 'Updated description',
        localId: 25,
        choiceId: 2,
        catId: 5,
        latitude: 51.0,
        longitude: 19.0,
        address: 'Lodz',
        animalMetadata: {'chip_number': '001'},
        thingMetadata: {'serial_number': 'SN002'},
        locale: 'pl',
        existingImages: ['old.jpg'],
        newImagePaths: ['new.jpg'],
      );

      expect(remote.calls, 1);
      expect(remote.method, 'updatePost');

      expect(remote.arguments, {
        'postId': 101,
        'category': 'animals',
        'title': 'Updated',
        'text': 'Updated description',
        'localId': 25,
        'choiceId': 2,
        'catId': 5,
        'latitude': 51.0,
        'longitude': 19.0,
        'address': 'Lodz',
        'animalMetadata': {'chip_number': '001'},
        'thingMetadata': {'serial_number': 'SN002'},
        'locale': 'pl',
        'existingImages': ['old.jpg'],
        'newImagePaths': ['new.jpg'],
      });
    });

    test('Empty collections are forwarded without modification', () async {
      await repository.updatePost(
        postId: 101,
        category: 'things',
        title: 'Updated',
        text: 'Description',
        localId: 25,
        choiceId: 1,
        locale: 'pl',
        animalMetadata: {},
        thingMetadata: {},
        existingImages: [],
        newImagePaths: [],
      );

      expect(remote.arguments['animalMetadata'], isEmpty);
      expect(remote.arguments['thingMetadata'], isEmpty);
      expect(remote.arguments['existingImages'], isEmpty);
      expect(remote.arguments['newImagePaths'], isEmpty);
    });
  });

  // ==========================================================================
  // DELETE POST
  // ==========================================================================

  group('Repository — delete contract', () {
    test('Forwards correct post ID and category exactly once', () async {
      await repository.deletePost(101, 'things');

      expect(remote.calls, 1);
      expect(remote.method, 'deletePost');

      expect(remote.arguments, {
        'postId': 101,
        'category': 'things',
      });
    });
  });

  // ==========================================================================
  // ERROR PROPAGATION
  // ==========================================================================

  group('Repository — remote error integrity', () {
    final operations = <String, Future<dynamic> Function(SearchRepositoryImpl)>{
      'getFiltersData': (repo) => repo.getFiltersData(
            category: 'people',
            locale: 'pl',
          ),
      'search': (repo) => repo.search(
            category: 'people',
            filters: {},
            locale: 'pl',
          ),
      'getPostDetails': (repo) => repo.getPostDetails(
            id: 101,
            category: 'people',
            locale: 'pl',
          ),
      'createPost': (repo) => repo.createPost(
            category: 'people',
            title: 'Title',
            text: 'Description',
            localId: 25,
            choiceId: 1,
            locale: 'pl',
            imagePaths: [],
          ),
      'updatePost': (repo) => repo.updatePost(
            postId: 101,
            category: 'people',
            title: 'Title',
            text: 'Description',
            localId: 25,
            choiceId: 1,
            locale: 'pl',
            existingImages: [],
            newImagePaths: [],
          ),
      'deletePost': (repo) => repo.deletePost(101, 'people'),
    };

    for (final entry in operations.entries) {
      test('${entry.key} preserves original remote error', () async {
        final failure = Exception('Simulated remote failure');

        remote.failure = failure;

        await expectLater(
          entry.value(repository),
          throwsA(same(failure)),
        );

        expect(remote.calls, 1);
      });
    }
  });

  // ==========================================================================
  // STRICT DATA CONTRACT
  // ==========================================================================

  group('Repository — invalid response handling', () {
    test('Unexpected search response type is rejected', () async {
      remote.response = ['unexpected'];

      await expectLater(
        repository.search(
          category: 'people',
          filters: {},
          locale: 'pl',
        ),
        throwsA(isA<TypeError>()),
      );
    });

    test('Unexpected filter model type is rejected', () async {
      remote.response = {
        'filters': 'invalid',
        'translations': <String, dynamic>{},
      };

      await expectLater(
        repository.getFiltersData(
          category: 'people',
          locale: 'pl',
        ),
        throwsA(isA<TypeError>()),
      );
    });
  });
}
