import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/comments/data/datasources/comment_remote_data_source.dart';

void main() {
  late Dio dio;
  late CommentRemoteDataSourceImpl source;
  late List<RequestOptions> requests;

  late int responseStatus;
  late dynamic responseBody;

  late bool networkFailure;

  // ==========================================================================
  // ISOLATED HTTP ENVIRONMENT
  // ==========================================================================

  setUp(() {
    requests = [];
    responseStatus = 200;
    networkFailure = false;

    responseBody = [
      {
        'id': 101,
        'body': 'Test comment',
        'user': {
          'username': 'TestUser',
        },
        'permissions': {
          'can_edit': true,
          'can_delete': false,
        },
      },
    ];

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
                error: 'Network failure',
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

    source = CommentRemoteDataSourceImpl(client: dio);
  });

  tearDown(() {
    dio.close(force: true);
  });

  // ==========================================================================
  // RAILS POLYMORPHIC ROUTES
  // ==========================================================================

  group('Comment Remote — Rails routes', () {
    const routes = {
      'people': '/api/v1/articles/25/comments',
      'article': '/api/v1/articles/25/comments',
      'animals': '/api/v1/senses/25/comments',
      'sense': '/api/v1/senses/25/comments',
      'things': '/api/v1/things/25/comments',
      'thing': '/api/v1/things/25/comments',
    };

    for (final entry in routes.entries) {
      test('Correct endpoint for ${entry.key}', () async {
        await source.getComments(25, entry.key);

        expect(requests, hasLength(1));
        expect(requests.single.method, 'GET');
        expect(requests.single.path, entry.value);
      });
    }

    test('Category normalization preserves route', () async {
      await source.getComments(25, '  ANIMALS  ');

      expect(
        requests.single.path,
        '/api/v1/senses/25/comments',
      );
    });
  });

  // ==========================================================================
  // GET COMMENTS
  // ==========================================================================

  group('Comment Remote — fetch contract', () {
    test('Rails comment response is deserialized', () async {
      final result = await source.getComments(25, 'people');

      expect(result, hasLength(1));
      expect(result.single.id, 101);
      expect(result.single.body, 'Test comment');
      expect(result.single.username, 'TestUser');
      expect(result.single.canEdit, isTrue);
      expect(result.single.canDelete, isFalse);
    });

    test('Empty server list is valid', () async {
      responseBody = [];

      final result = await source.getComments(25, 'people');

      expect(result, isEmpty);
    });

    test('Unexpected response root is rejected', () async {
      responseBody = {'unexpected': 'object'};

      await expectLater(
        source.getComments(25, 'people'),
        throwsA(isA<FormatException>()),
      );
    });

    test('Invalid comment entry is rejected', () async {
      responseBody = [
        {'id': 101},
        'invalid',
      ];

      await expectLater(
        source.getComments(25, 'people'),
        throwsA(isA<FormatException>()),
      );
    });

    test('HTTP 404 fetch response is rejected', () async {
      responseStatus = 404;

      responseBody = {
        'error': 'Parent record not found',
      };

      await expectLater(
        source.getComments(25, 'people'),
        throwsA(
          predicate(
            (error) => error.toString().contains(
                  'Parent record not found',
                ),
          ),
        ),
      );
    });

    test('Fetch network failure is propagated', () async {
      networkFailure = true;

      await expectLater(
        source.getComments(25, 'people'),
        throwsA(isA<DioException>()),
      );
    });
  });

  // ==========================================================================
  // CREATE COMMENT
  // ==========================================================================

  group('Comment Remote — creation contract', () {
    test('Uses correct POST endpoint and Rails body', () async {
      responseStatus = 201;

      responseBody = {
        'message': 'Comment created',
      };

      await source.createComment(
        25,
        'animals',
        'New comment',
      );

      expect(requests.single.method, 'POST');

      expect(
        requests.single.path,
        '/api/v1/senses/25/comments',
      );

      expect(requests.single.data, {
        'comment': {
          'body': 'New comment',
        },
      });
    });

    test('Preserves server moderation message and warning', () async {
      responseStatus = 201;

      responseBody = {
        'message': 'Comment submitted',
        'warning': 'Content requires review',
      };

      final result = await source.createComment(
        25,
        'people',
        'Moderated comment',
      );

      expect(result['message'], 'Comment submitted');

      expect(
        result['warning'],
        'Content requires review',
      );
    });

    test('Creation network error is propagated', () async {
      networkFailure = true;

      await expectLater(
        source.createComment(25, 'people', 'Comment'),
        throwsA(isA<DioException>()),
      );
    });
  });

  // ==========================================================================
  // UPDATE COMMENT
  // ==========================================================================

  group('Comment Remote — update contract', () {
    test('Uses PATCH and correct comment ID', () async {
      responseBody = {
        'message': 'Comment updated',
      };

      await source.updateComment(
        101,
        'Updated comment',
      );

      expect(requests.single.method, 'PATCH');

      expect(
        requests.single.path,
        '/api/v1/comments/101',
      );

      expect(requests.single.data, {
        'comment': {
          'body': 'Updated comment',
        },
      });
    });

    test('Preserves update warning', () async {
      responseBody = {
        'message': 'Comment updated',
        'warning': 'Review required',
      };

      final result = await source.updateComment(
        101,
        'Updated',
      );

      expect(result['message'], 'Comment updated');
      expect(result['warning'], 'Review required');
    });

    test('Update network error is propagated', () async {
      networkFailure = true;

      await expectLater(
        source.updateComment(101, 'Updated'),
        throwsA(isA<DioException>()),
      );
    });
  });

  // ==========================================================================
  // DELETE COMMENT
  // ==========================================================================

  group('Comment Remote — deletion contract', () {
    test('Uses DELETE and correct comment ID', () async {
      responseBody = {
        'message': 'Comment deleted',
      };

      await source.deleteComment(101);

      expect(requests.single.method, 'DELETE');

      expect(
        requests.single.path,
        '/api/v1/comments/101',
      );
    });

    test('Preserves deletion confirmation', () async {
      responseBody = {
        'message': 'Comment deleted',
      };

      final result = await source.deleteComment(101);

      expect(result['message'], 'Comment deleted');
    });

    test('Delete network error is propagated', () async {
      networkFailure = true;

      await expectLater(
        source.deleteComment(101),
        throwsA(isA<DioException>()),
      );
    });
  });

  // ==========================================================================
  // HTTP ERROR INTEGRITY
  // ==========================================================================

  group('Comment Remote — HTTP error integrity', () {
    final operations = <String, Future<Map<String, dynamic>> Function()>{
      'POST': () => source.createComment(
            25,
            'people',
            'Comment',
          ),
      'PATCH': () => source.updateComment(
            101,
            'Updated',
          ),
      'DELETE': () => source.deleteComment(101),
    };

    for (final operation in operations.entries) {
      for (final status in [401, 403, 404, 422, 500]) {
        test(
          '${operation.key} HTTP $status cannot report success',
          () async {
            responseStatus = status;

            responseBody = {
              'error': 'Rails error $status',
            };

            await expectLater(
              operation.value(),
              throwsA(
                isA<DioException>()
                    .having(
                      (error) => error.response?.statusCode,
                      'HTTP status',
                      status,
                    )
                    .having(
                      (error) => error.response?.data,
                      'Rails response',
                      responseBody,
                    ),
              ),
            );
          },
        );
      }
    }
  });

  // ==========================================================================
  // SUCCESSFUL EMPTY RESPONSES
  // ==========================================================================

  group('Comment Remote — HTTP 204 compatibility', () {
    test('Successful empty PATCH response does not crash', () async {
      responseStatus = 204;
      responseBody = null;

      final result = await source.updateComment(
        101,
        'Updated',
      );

      expect(result, isEmpty);
    });

    test('Successful empty DELETE response does not crash', () async {
      responseStatus = 204;
      responseBody = null;

      final result = await source.deleteComment(101);

      expect(result, isEmpty);
    });
  });
}
