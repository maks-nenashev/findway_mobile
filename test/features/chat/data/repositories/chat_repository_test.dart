import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/chat/data/repositories/chat_repository.dart';

// ============================================================
// FINDWAY — CHAT REPOSITORY HTTP CONTRACT
// ============================================================

Map<String, dynamic> messageJson() {
  return {
    'id': 101,
    'sender_id': 11,
    'body': 'Hello FindWay',
    'created_at': '2026-12-21T10:00:00Z',
    'read': false,
  };
}

void main() {
  late Dio dio;
  late ChatRepository repository;

  late RequestOptions lastRequest;

  late int statusCode;
  late dynamic responseBody;
  late bool networkFailure;

  setUp(() {
    statusCode = 200;
    responseBody = <String, dynamic>{};
    networkFailure = false;

    // Deliberately allow every HTTP status to reach
    // repository-level response processing.
    dio = Dio(
      BaseOptions(
        baseUrl: 'https://example.test',
        validateStatus: (_) => true,
      ),
    );

    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          lastRequest = options;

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
              statusCode: statusCode,
              data: responseBody,
            ),
          );
        },
      ),
    );

    repository = ChatRepository(client: dio);
  });

  tearDown(() {
    dio.close(force: true);
  });

  // ==========================================================
  // CONVERSATION
  // ==========================================================

  group('ChatRepository — conversation', () {
    test('Correct endpoint, locale and message parsing', () async {
      responseBody = {
        'messages': [messageJson()],
      };

      final messages = await repository.getConversation(
        22,
        'pl',
      );

      expect(lastRequest.method, 'GET');
      expect(lastRequest.path, '/api/v1/messages/22');
      expect(lastRequest.queryParameters['locale'], 'pl');

      expect(messages, hasLength(1));
      expect(messages.single.id, 101);
      expect(messages.single.senderId, 11);
      expect(messages.single.body, 'Hello FindWay');
    });

    test('Empty conversation is valid', () async {
      responseBody = {
        'messages': [],
      };

      final result = await repository.getConversation(
        22,
        'pl',
      );

      expect(result, isEmpty);
    });

    test('Network failure is propagated', () async {
      networkFailure = true;

      await expectLater(
        repository.getConversation(22, 'pl'),
        throwsA(isA<Exception>()),
      );
    });

    for (final status in [401, 404]) {
      test('HTTP $status cannot return successful conversation', () async {
        statusCode = status;

        responseBody = {
          'error': 'Conversation request rejected',
        };

        await expectLater(
          repository.getConversation(22, 'pl'),
          throwsA(isA<Exception>()),
        );
      });
    }
  });

  // ==========================================================
  // INBOX
  // ==========================================================

  group('ChatRepository — inbox', () {
    test('Correct endpoint and conversation response', () async {
      responseBody = {
        'conversations': [
          {
            'recipient_id': 22,
            'username': 'FindWayUser',
          },
        ],
      };

      final result = await repository.getInbox('be_fr');

      expect(lastRequest.method, 'GET');
      expect(lastRequest.path, '/api/v1/messages');
      expect(
        lastRequest.queryParameters['locale'],
        'be_fr',
      );

      expect(result, hasLength(1));
      expect(result.single['recipient_id'], 22);
    });

    test('Empty inbox is valid', () async {
      responseBody = {
        'conversations': [],
      };

      expect(
        await repository.getInbox('pl'),
        isEmpty,
      );
    });

    for (final status in [403, 500]) {
      test('HTTP $status cannot return successful inbox', () async {
        statusCode = status;

        responseBody = {
          'error': 'Inbox request rejected',
        };

        await expectLater(
          repository.getInbox('pl'),
          throwsA(isA<Exception>()),
        );
      });
    }
  });

  // ==========================================================
  // SEND MESSAGE
  // ==========================================================

  group('ChatRepository — send message', () {
    for (final status in [200, 201]) {
      test('HTTP $status preserves Rails message contract', () async {
        statusCode = status;
        responseBody = messageJson();

        final message = await repository.sendMessage(
          22,
          'Hello FindWay',
          'uk',
        );

        expect(lastRequest.method, 'POST');
        expect(lastRequest.path, '/api/v1/messages');

        expect(lastRequest.data, {
          'message': {
            'recipient_id': 22,
            'body': 'Hello FindWay',
          },
          'locale': 'uk',
        });

        expect(message.id, 101);
        expect(message.body, 'Hello FindWay');
      });
    }

    test('Network failure is propagated', () async {
      networkFailure = true;

      await expectLater(
        repository.sendMessage(22, 'Test', 'pl'),
        throwsA(isA<Exception>()),
      );
    });

    for (final status in [401, 422]) {
      test('HTTP $status cannot report successful send', () async {
        statusCode = status;

        // A structurally valid message must not override
        // an unsuccessful HTTP status.
        responseBody = messageJson();

        await expectLater(
          repository.sendMessage(22, 'Test', 'pl'),
          throwsA(isA<Exception>()),
        );
      });
    }
  });

  // ==========================================================
  // DELETE CONVERSATION
  // ==========================================================

  group('ChatRepository — delete conversation', () {
    for (final status in [200, 204]) {
      test('HTTP $status confirms deletion', () async {
        statusCode = status;

        responseBody = status == 204 ? null : {'success': true};

        await repository.deleteConversation(22);

        expect(lastRequest.method, 'DELETE');

        expect(
          lastRequest.path,
          '/api/v1/messages/purge',
        );

        expect(
          lastRequest.queryParameters['recipient_id'],
          22,
        );
      });
    }

    for (final status in [403, 500]) {
      test('HTTP $status cannot report successful deletion', () async {
        statusCode = status;

        responseBody = {
          'error': 'Deletion rejected',
        };

        await expectLater(
          repository.deleteConversation(22),
          throwsA(isA<Exception>()),
        );
      });
    }
  });

  // ==========================================================
  // CENTRALIZED RAILS TRANSLATIONS
  // ==========================================================

  group('ChatRepository — Rails translations', () {
    test('Correct metadata endpoint and locale', () async {
      responseBody = {
        'translations': {
          'chat.title': 'Wiadomości',
          'locale_code': 'pl',
        },
      };

      final result = await repository.getTranslations('pl');

      expect(lastRequest.method, 'GET');

      expect(
        lastRequest.path,
        '/api/v1/search/new_meta',
      );

      expect(lastRequest.queryParameters['locale'], 'pl');
      expect(result['chat.title'], 'Wiadomości');
    });

    test('Malformed translation response uses fallback', () async {
      responseBody = {
        'translations': ['invalid'],
      };

      expect(
        await repository.getTranslations('pl'),
        isEmpty,
      );
    });

    test('Network failure does not block translations fallback', () async {
      networkFailure = true;

      expect(
        await repository.getTranslations('pl'),
        isEmpty,
      );
    });

    test('HTTP error cannot populate translation cache', () async {
      statusCode = 403;

      responseBody = {
        'translations': {
          'chat.title': 'Invalid response',
        },
      };

      expect(
        await repository.getTranslations('pl'),
        isEmpty,
      );
    });
  });

  // ==========================================================
  // NOTIFICATION COUNTER
  // ==========================================================

  group('ChatRepository — unread counter', () {
    for (final value in <dynamic>[7, '7']) {
      test('Unread counter supports ${value.runtimeType}', () async {
        responseBody = {
          'unread_total': value,
        };

        expect(
          await repository.getTotalUnreadCount(),
          7,
        );

        expect(lastRequest.method, 'GET');

        expect(
          lastRequest.path,
          '/api/v1/messages/unread_total',
        );
      });
    }

    test('Malformed counter returns zero', () async {
      responseBody = {
        'unread_total': 'invalid',
      };

      expect(
        await repository.getTotalUnreadCount(),
        0,
      );
    });

    test('Missing counter returns zero', () async {
      responseBody = {};

      expect(
        await repository.getTotalUnreadCount(),
        0,
      );
    });

    test('Network failure preserves existing zero fallback', () async {
      networkFailure = true;

      expect(
        await repository.getTotalUnreadCount(),
        0,
      );
    });

    for (final status in [401, 500]) {
      test('HTTP $status cannot produce unread count', () async {
        statusCode = status;

        responseBody = {
          'unread_total': 99,
        };

        expect(
          await repository.getTotalUnreadCount(),
          0,
        );
      });
    }

    test('Negative unread count must not reach UI', () async {
      responseBody = {
        'unread_total': -5,
      };

      expect(
        await repository.getTotalUnreadCount(),
        0,
      );
    });
  });
}
