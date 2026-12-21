import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/search/data/datasources/search_remote_data_source.dart';

void main() {
  late Dio dio;
  late SearchRemoteDataSourceImpl source;
  late List<RequestOptions> requests;
  late Directory tempDir;

  late int responseStatus;
  late dynamic responseBody;
  late bool networkFailure;

  // ==========================================================================
  // ISOLATED TEST ENVIRONMENT
  // ==========================================================================

  setUp(() {
    requests = [];
    responseStatus = 200;
    responseBody = {'success': true};
    networkFailure = false;

    tempDir = Directory.systemTemp.createTempSync(
      'findway-mutation-test-',
    );

    dio = Dio(
      BaseOptions(baseUrl: 'https://findway.test'),
    );

    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options);

          if (networkFailure) {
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
              statusCode: responseStatus,
              data: responseBody,
            ),
          );
        },
      ),
    );

    source = SearchRemoteDataSourceImpl(client: dio);
  });

  tearDown(() {
    dio.close(force: true);

    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Future<void> update({
    String category = 'people',
    int? catId,
    double? latitude,
    double? longitude,
    String? address,
    Map<String, dynamic>? animalMetadata,
    Map<String, dynamic>? thingMetadata,
    List<String> existingImages = const [],
    List<String> newImagePaths = const [],
  }) {
    return source.updatePost(
      postId: 101,
      category: category,
      title: 'Updated title',
      text: 'Updated description',
      localId: 25,
      choiceId: 2,
      catId: catId,
      latitude: latitude,
      longitude: longitude,
      address: address,
      animalMetadata: animalMetadata,
      thingMetadata: thingMetadata,
      locale: 'pl',
      existingImages: existingImages,
      newImagePaths: newImagePaths,
    );
  }

  FormData form() {
    return requests.single.data as FormData;
  }

  Map<String, String> fields() {
    return Map<String, String>.fromEntries(form().fields);
  }

  String createTempFile(String name) {
    final file = File(
      '${tempDir.path}${Platform.pathSeparator}$name',
    );

    file.writeAsBytesSync([1, 2, 3, 4]);

    return file.path;
  }

  // ==========================================================================
  // UPDATE POST — HTTP CONTRACT
  // ==========================================================================

  group('UpdatePost — HTTP contract', () {
    test('Uses PATCH and correct post identifier', () async {
      await update();

      expect(requests, hasLength(1));
      expect(requests.single.method, 'PATCH');
      expect(requests.single.path, '/api/v1/posts/101');
      expect(requests.single.data, isA<FormData>());
    });

    test('Preserves required Rails fields', () async {
      await update();

      expect(fields()['category'], 'people');
      expect(fields()['title'], 'Updated title');
      expect(fields()['text'], 'Updated description');
      expect(fields()['local_id'], '25');
      expect(fields()['choice_id'], '2');
      expect(fields()['locale'], 'pl');
    });

    const categories = {
      'people': 'live_id',
      'animals': 'cat_id',
      'things': 'phone_id',
    };

    for (final entry in categories.entries) {
      test('${entry.key} uses ${entry.value}', () async {
        await update(
          category: entry.key,
          catId: 7,
        );

        expect(fields()[entry.value], '7');

        for (final otherKey in categories.values) {
          if (otherKey != entry.value) {
            expect(fields().containsKey(otherKey), isFalse);
          }
        }
      });
    }

    test('Uppercase category is normalized', () async {
      await update(
        category: 'THINGS',
        catId: 10,
      );

      expect(fields()['category'], 'things');
      expect(fields()['phone_id'], '10');
    });
  });

  // ==========================================================================
  // UPDATE POST — GEOGRAPHIC AND JSONB METADATA
  // ==========================================================================

  group('UpdatePost — metadata', () {
    test('Updated geographic coordinates are forwarded', () async {
      await update(
        latitude: 51.7592,
        longitude: 19.456,
        address: 'Lodz',
      );

      expect(fields()['latitude'], '51.7592');
      expect(fields()['longitude'], '19.456');
      expect(fields()['address'], 'Lodz');
    });

    test('Zero coordinates remain valid', () async {
      await update(
        latitude: 0,
        longitude: 0,
      );

      expect(fields()['latitude'], '0.0');
      expect(fields()['longitude'], '0.0');
    });

    test('Animal identification metadata is preserved', () async {
      await update(
        category: 'animals',
        animalMetadata: {
          'chip_number': '001234567890123',
        },
      );

      expect(
        fields()['animal_metadata[chip_number]'],
        '001234567890123',
      );
    });

    test('Thing identification metadata is preserved', () async {
      await update(
        category: 'things',
        thingMetadata: {
          'imei': '001234567890123',
          'serial_number': 'SN001',
        },
      );

      expect(
        fields()['thing_metadata[imei]'],
        '001234567890123',
      );

      expect(
        fields()['thing_metadata[serial_number]'],
        'SN001',
      );
    });
  });

  // ==========================================================================
  // UPDATE POST — IMAGE MANAGEMENT
  // ==========================================================================

  group('UpdatePost — image management', () {
    test('Existing image references are preserved', () async {
      const images = [
        'https://example.com/first.jpg',
        'https://example.com/second.jpg',
      ];

      await update(existingImages: images);

      final retained = form()
          .fields
          .where((entry) => entry.key == 'existing_images[]')
          .map((entry) => entry.value)
          .toList();

      expect(retained, images);
      expect(form().files, isEmpty);
    });

    test('New images use the new_images multipart field', () async {
      final first = createTempFile('first.jpg');
      final second = createTempFile('second.png');

      await update(
        newImagePaths: [first, second],
      );

      expect(form().files, hasLength(2));

      for (final entry in form().files) {
        expect(entry.key, 'new_images[]');
      }

      expect(form().files[0].value.filename, 'first.jpg');
      expect(form().files[1].value.filename, 'second.png');
    });

    test('Existing and new images can coexist', () async {
      final newFile = createTempFile('new.jpg');

      await update(
        existingImages: ['https://example.com/old.jpg'],
        newImagePaths: [newFile],
      );

      final retained = form()
          .fields
          .where((entry) => entry.key == 'existing_images[]')
          .map((entry) => entry.value)
          .toList();

      expect(retained, ['https://example.com/old.jpg']);
      expect(form().files, hasLength(1));
      expect(form().files.single.value.filename, 'new.jpg');
    });

    test('Missing image prevents incomplete update', () async {
      await expectLater(
        update(
          newImagePaths: [
            '${tempDir.path}/missing.jpg',
          ],
        ),
        throwsA(isA<FileSystemException>()),
      );

      expect(requests, isEmpty);
    });

    test('Image input collections are not mutated', () async {
      final existing = [
        'https://example.com/original.jpg',
      ];

      final newFile = createTempFile('new.jpg');

      final newPaths = [newFile];

      await update(
        existingImages: existing,
        newImagePaths: newPaths,
      );

      expect(existing, [
        'https://example.com/original.jpg',
      ]);

      expect(newPaths, [newFile]);
    });
  });

  // ==========================================================================
  // UPDATE POST — RESPONSE INTEGRITY
  // ==========================================================================

  group('UpdatePost — response integrity', () {
    for (final status in [200, 204]) {
      test('HTTP $status completes successfully', () async {
        responseStatus = status;

        if (status == 204) {
          responseBody = null;
        }

        await expectLater(update(), completes);
      });
    }

    for (final status in [401, 403, 404, 422, 500]) {
      test('HTTP $status rejects update', () async {
        responseStatus = status;
        responseBody = {'error': 'Update failed'};

        await expectLater(
          update(),
          throwsA(isA<Exception>()),
        );
      });
    }

    test('Network failure is propagated', () async {
      networkFailure = true;

      await expectLater(
        update(),
        throwsA(isA<DioException>()),
      );
    });
  });

  // ==========================================================================
  // DELETE POST — HTTP CONTRACT
  // ==========================================================================

  group('DeletePost — request contract', () {
    for (final category in ['people', 'animals', 'things']) {
      test('Deletes correct post in $category', () async {
        await source.deletePost(101, category);

        expect(requests, hasLength(1));
        expect(requests.single.method, 'DELETE');
        expect(requests.single.path, '/api/v1/posts/101');

        expect(
          requests.single.queryParameters['category'],
          category,
        );
      });
    }

    test('No request body is required', () async {
      await source.deletePost(101, 'people');

      expect(requests.single.data, isNull);
    });
  });

  // ==========================================================================
  // DELETE POST — RESPONSE INTEGRITY
  // ==========================================================================

  group('DeletePost — response integrity', () {
    for (final status in [200, 204]) {
      test('HTTP $status completes successfully', () async {
        responseStatus = status;

        if (status == 204) {
          responseBody = null;
        }

        await expectLater(
          source.deletePost(101, 'people'),
          completes,
        );
      });
    }

    for (final status in [401, 403, 404, 422, 500]) {
      test('HTTP $status rejects deletion', () async {
        responseStatus = status;
        responseBody = {'error': 'Delete failed'};

        await expectLater(
          source.deletePost(101, 'people'),
          throwsA(isA<Exception>()),
        );
      });
    }

    test('Network failure is propagated', () async {
      networkFailure = true;

      await expectLater(
        source.deletePost(101, 'people'),
        throwsA(isA<DioException>()),
      );
    });
  });
}
