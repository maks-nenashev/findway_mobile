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
  // ISOLATED HTTP AND FILE ENVIRONMENT
  // ==========================================================================

  setUp(() {
    requests = [];
    responseStatus = 201;
    responseBody = {'id': 101, 'success': true};
    networkFailure = false;

    tempDir = Directory.systemTemp.createTempSync(
      'findway-create-test-',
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

  Future<Map<String, dynamic>> create({
    String category = 'people',
    int? catId,
    double? latitude,
    double? longitude,
    String? address,
    Map<String, dynamic>? animalMetadata,
    Map<String, dynamic>? thingMetadata,
    List<String> imagePaths = const [],
  }) {
    return source.createPost(
      category: category,
      title: 'Test title',
      text: 'Test description',
      localId: 25,
      choiceId: 1,
      catId: catId,
      latitude: latitude,
      longitude: longitude,
      address: address,
      animalMetadata: animalMetadata,
      thingMetadata: thingMetadata,
      locale: 'pl',
      imagePaths: imagePaths,
    );
  }

  FormData requestForm() {
    return requests.single.data as FormData;
  }

  Map<String, String> fields() {
    return Map<String, String>.fromEntries(
      requestForm().fields,
    );
  }

  String createTempFile(String name) {
    final file = File(
      '${tempDir.path}${Platform.pathSeparator}$name',
    );

    file.writeAsBytesSync([1, 2, 3, 4]);

    return file.path;
  }

  // ==========================================================================
  // HTTP AND BASIC REQUEST CONTRACT
  // ==========================================================================

  group('CreatePost — HTTP contract', () {
    test('Uses POST and correct endpoint', () async {
      await create();

      expect(requests, hasLength(1));
      expect(requests.single.method, 'POST');
      expect(requests.single.path, '/api/v1/posts');
      expect(requests.single.data, isA<FormData>());
    });

    test('Preserves required Rails fields', () async {
      await create();

      expect(fields(), containsPair('category', 'people'));
      expect(fields(), containsPair('title', 'Test title'));
      expect(fields(), containsPair('text', 'Test description'));
      expect(fields(), containsPair('local_id', '25'));
      expect(fields(), containsPair('choice_id', '1'));
      expect(fields(), containsPair('locale', 'pl'));
    });

    test('Requests JSON response', () async {
      await create();

      final headers = requests.single.headers;

      expect(
        headers.entries.any(
          (entry) =>
              entry.key.toLowerCase() == 'accept' &&
              entry.value == 'application/json',
        ),
        isTrue,
      );
    });
  });

  // ==========================================================================
  // RAILS CATEGORY MAPPING
  // ==========================================================================

  group('CreatePost — category mapping', () {
    const categories = {
      'people': 'live_id',
      'animals': 'cat_id',
      'things': 'phone_id',
    };

    for (final entry in categories.entries) {
      test('${entry.key} uses ${entry.value}', () async {
        await create(
          category: entry.key,
          catId: 7,
        );

        final data = fields();

        expect(data[entry.value], '7');

        for (final otherKey in categories.values) {
          if (otherKey != entry.value) {
            expect(data.containsKey(otherKey), isFalse);
          }
        }
      });
    }

    test('Uppercase category is normalized', () async {
      await create(
        category: 'THINGS',
        catId: 10,
      );

      expect(fields()['category'], 'things');
      expect(fields()['phone_id'], '10');
    });

    test('Missing subcategory is not fabricated', () async {
      await create();

      expect(fields().containsKey('live_id'), isFalse);
      expect(fields().containsKey('cat_id'), isFalse);
      expect(fields().containsKey('phone_id'), isFalse);
    });
  });

  // ==========================================================================
  // POSTGIS
  // ==========================================================================

  group('CreatePost — geographic metadata', () {
    test('Coordinates and address are forwarded', () async {
      await create(
        latitude: 51.7592,
        longitude: 19.456,
        address: 'Piotrkowska, Lodz',
      );

      expect(fields()['latitude'], '51.7592');
      expect(fields()['longitude'], '19.456');
      expect(fields()['address'], 'Piotrkowska, Lodz');
    });

    test('Zero coordinates remain valid', () async {
      await create(
        latitude: 0,
        longitude: 0,
      );

      expect(fields()['latitude'], '0.0');
      expect(fields()['longitude'], '0.0');
    });

    test('Missing coordinates and empty address are omitted', () async {
      await create(address: '');

      expect(fields().containsKey('latitude'), isFalse);
      expect(fields().containsKey('longitude'), isFalse);
      expect(fields().containsKey('address'), isFalse);
    });
  });

  // ==========================================================================
  // JSONB IDENTIFICATION METADATA
  // ==========================================================================

  group('CreatePost — JSONB metadata', () {
    test('Animal identification metadata is encoded', () async {
      await create(
        category: 'animals',
        animalMetadata: {
          'chip_number': '001234567890123',
          'passport_number': 'PL001',
        },
      );

      expect(
        fields()['animal_metadata[chip_number]'],
        '001234567890123',
      );

      expect(
        fields()['animal_metadata[passport_number]'],
        'PL001',
      );
    });

    test('Thing identification metadata is encoded', () async {
      await create(
        category: 'things',
        thingMetadata: {
          'vin': 'TESTVIN1234567890',
          'imei': '001234567890123',
          'serial_number': 'SN001',
        },
      );

      expect(
        fields()['thing_metadata[vin]'],
        'TESTVIN1234567890',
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

    test('Empty optional metadata is omitted', () async {
      await create(
        animalMetadata: {},
        thingMetadata: {},
      );

      expect(
        fields().keys.any(
              (key) => key.startsWith('animal_metadata'),
            ),
        isFalse,
      );

      expect(
        fields().keys.any(
              (key) => key.startsWith('thing_metadata'),
            ),
        isFalse,
      );
    });
  });

  // ==========================================================================
  // MULTIPART FILES
  // ==========================================================================

  group('CreatePost — multipart uploads', () {
    test('No images produces an empty file collection', () async {
      await create();

      expect(requestForm().files, isEmpty);
    });

    test('Multiple files preserve field names and filenames', () async {
      final first = createTempFile('first.jpg');
      final second = createTempFile('second.png');

      await create(imagePaths: [first, second]);

      final files = requestForm().files;

      expect(files, hasLength(2));

      expect(
        files.map((entry) => entry.key).toList(),
        ['images[]', 'images[]'],
      );

      expect(files[0].value.filename, 'first.jpg');
      expect(files[1].value.filename, 'second.png');
      expect(files[0].value.length, 4);
      expect(files[1].value.length, 4);
    });

    test('Missing file prevents sending incomplete request', () async {
      final missing = '${tempDir.path}/nonexistent-image.jpg';

      await expectLater(
        create(imagePaths: [missing]),
        throwsA(isA<FileSystemException>()),
      );

      expect(requests, isEmpty);
    });
  });

  // ==========================================================================
  // RESPONSE HANDLING
  // ==========================================================================

  group('CreatePost — successful responses', () {
    test('HTTP 201 returns Rails response', () async {
      responseStatus = 201;

      final result = await create();

      expect(result['id'], 101);
      expect(result['success'], isTrue);
    });

    test('HTTP 200 returns Rails response', () async {
      responseStatus = 200;

      final result = await create();

      expect(result['id'], 101);
    });

    test('Unexpected response format is rejected', () async {
      responseBody = [];

      await expectLater(
        create(),
        throwsA(isA<Exception>()),
      );
    });

    test('Network failure is propagated', () async {
      networkFailure = true;

      await expectLater(
        create(),
        throwsA(isA<DioException>()),
      );
    });
  });

  // ==========================================================================
  // INTEGRITY — FALSE SUCCESS PREVENTION
  // ==========================================================================

  group('CreatePost — HTTP error integrity', () {
    for (final status in [401, 403, 404, 422, 500]) {
      test('HTTP $status must not report successful creation', () async {
        responseStatus = status;

        responseBody = {
          'error': 'Simulated Rails error $status',
        };

        await expectLater(
          create(),
          throwsA(
            isA<DioException>()
                .having(
                  (error) => error.response?.statusCode,
                  'HTTP status',
                  status,
                )
                .having(
                  (error) => error.response?.data,
                  'Rails error response',
                  responseBody,
                ),
          ),
        );
      });
    }
  });
}
