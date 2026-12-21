import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/profile/data/repositories/profile_repository.dart';

void main() {
  late Dio dio;
  late ProfileRepository repository;
  late List<RequestOptions> requests;
  late Directory tempDir;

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

    responseBody = {
      'user': {
        'id': 42,
        'username': 'TestUser',
        'email': 'user@example.com',
        'avatar_url': 'old.jpg',
      },
      'stats': {
        'total_ads': 15,
        'unread_messages': 3,
      },
      'ads_sections': [],
    };

    tempDir = Directory.systemTemp.createTempSync(
      'findway-profile-test-',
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

    repository = ProfileRepository(client: dio);
  });

  tearDown(() {
    dio.close(force: true);

    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  String tempAvatar() {
    final file = File(
      '${tempDir.path}${Platform.pathSeparator}avatar.jpg',
    );

    file.writeAsBytesSync([1, 2, 3, 4]);

    return file.path;
  }

  // ==========================================================================
  // LOCALE CONTRACT — ALL SUPPORTED FINDWAY LOCALES
  // ==========================================================================

  group('ProfileRepository — locale consistency', () {
    const supportedLocales = [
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

    for (final locale in supportedLocales) {
      test('Preserves backend locale $locale', () async {
        await repository.getDashboard(locale: locale);

        expect(
          requests.single.queryParameters['locale'],
          locale,
        );
      });
    }

    test('Legacy Czech locale is normalized', () async {
      await repository.getDashboard(locale: 'cz');

      expect(
        requests.single.queryParameters['locale'],
        'cs',
      );
    });

    test('Unsupported locale falls back to English', () async {
      await repository.getDashboard(locale: 'xx_invalid');

      expect(
        requests.single.queryParameters['locale'],
        'en',
      );
    });

    test('Locale whitespace and case are normalized', () async {
      await repository.getDashboard(locale: ' PL ');

      expect(
        requests.single.queryParameters['locale'],
        'pl',
      );
    });

    test('Regional English locale remains supported', () async {
      await repository.getDashboard(locale: 'en-US');

      expect(
        requests.single.queryParameters['locale'],
        'en',
      );
    });
  });

  // ==========================================================================
  // DASHBOARD HTTP CONTRACT
  // ==========================================================================

  group('ProfileRepository — dashboard HTTP contract', () {
    test('Uses correct endpoint and parses dashboard', () async {
      final result = await repository.getDashboard(
        locale: 'pl',
      );

      expect(requests, hasLength(1));
      expect(requests.single.method, 'GET');

      expect(
        requests.single.path,
        '/api/v1/dashboard',
      );

      expect(result.user.id, 42);
      expect(result.user.username, 'TestUser');
      expect(result.stats.totalAds, 15);
      expect(result.stats.unreadMessages, 3);
    });

    test('HTTP 401 dashboard is rejected', () async {
      responseStatus = 401;

      responseBody = {
        'error': 'Unauthorized',
      };

      await expectLater(
        repository.getDashboard(locale: 'pl'),
        throwsA(isA<Exception>()),
      );
    });

    test('Missing dashboard response is rejected', () async {
      responseBody = null;

      await expectLater(
        repository.getDashboard(locale: 'pl'),
        throwsA(isA<Exception>()),
      );
    });

    test('Dashboard network failure is propagated', () async {
      networkFailure = true;

      await expectLater(
        repository.getDashboard(locale: 'pl'),
        throwsA(isA<DioException>()),
      );
    });
  });

  // ==========================================================================
  // AVATAR UPLOAD
  // ==========================================================================

  group('ProfileRepository — avatar upload', () {
    test('Uses correct PATCH endpoint and multipart field', () async {
      responseBody = {
        'avatar_url': 'https://example.com/new.jpg',
      };

      final result = await repository.uploadAvatar(
        tempAvatar(),
      );

      expect(requests.single.method, 'PATCH');

      expect(
        requests.single.path,
        '/api/v1/profile/avatar',
      );

      final form = requests.single.data as FormData;

      expect(form.files, hasLength(1));
      expect(form.files.single.key, 'avatar');
      expect(form.files.single.value.filename, 'avatar.jpg');
      expect(form.files.single.value.length, 4);

      expect(result, 'https://example.com/new.jpg');
    });

    test('HTTP 401 upload is rejected', () async {
      responseStatus = 401;

      responseBody = {
        'error': 'Unauthorized',
      };

      await expectLater(
        repository.uploadAvatar(tempAvatar()),
        throwsA(isA<Exception>()),
      );
    });

    test('Upload preserves Rails validation error', () async {
      responseStatus = 422;

      responseBody = {
        'error': 'Avatar file is too large',
      };

      await expectLater(
        repository.uploadAvatar(tempAvatar()),
        throwsA(
          predicate(
            (error) => error.toString().contains(
                  'Avatar file is too large',
                ),
          ),
        ),
      );
    });

    test('Missing avatar file prevents HTTP request', () async {
      final missing = '${tempDir.path}/nonexistent-avatar.jpg';

      await expectLater(
        repository.uploadAvatar(missing),
        throwsA(isA<Exception>()),
      );

      expect(requests, isEmpty);
    });
  });

  // ==========================================================================
  // AVATAR RESET
  // ==========================================================================

  group('ProfileRepository — avatar reset', () {
    test('Uses DELETE and returns default avatar', () async {
      responseBody = {
        'avatar_url': 'https://example.com/default.jpg',
      };

      final result = await repository.resetAvatar();

      expect(requests.single.method, 'DELETE');

      expect(
        requests.single.path,
        '/api/v1/profile/avatar',
      );

      expect(result, 'https://example.com/default.jpg');
    });

    test('Null avatar URL remains valid', () async {
      responseBody = {
        'avatar_url': null,
      };

      expect(await repository.resetAvatar(), isNull);
    });

    test('HTTP 204 reset supports empty successful response', () async {
      responseStatus = 204;
      responseBody = null;

      expect(await repository.resetAvatar(), isNull);
    });

    test('Reset preserves original Rails access error', () async {
      responseStatus = 403;

      responseBody = {
        'error': 'Avatar reset forbidden',
      };

      await expectLater(
        repository.resetAvatar(),
        throwsA(
          predicate(
            (error) => error.toString().contains(
                  'Avatar reset forbidden',
                ),
          ),
        ),
      );
    });
  });

  // ==========================================================================
  // ACCOUNT DELETE — HTTP CONTRACT
  // ==========================================================================

  group('ProfileRepository — account deletion', () {
    for (final status in [200, 204]) {
      test('HTTP $status confirms successful deletion', () async {
        responseStatus = status;

        responseBody = status == 204 ? null : {'success': true};

        await expectLater(
          repository.deleteAccount(),
          completes,
        );

        expect(requests, hasLength(1));
        expect(requests.single.method, 'DELETE');

        expect(
          requests.single.path,
          '/api/v1/auth/account',
        );
      });
    }

    for (final status in [401, 403, 422, 500]) {
      test('HTTP $status rejects account deletion', () async {
        responseStatus = status;

        responseBody = {
          'error': 'Account deletion failed',
        };

        await expectLater(
          repository.deleteAccount(),
          throwsA(isA<Exception>()),
        );
      });
    }

    test('Account deletion preserves Rails denial message', () async {
      responseStatus = 403;

      responseBody = {
        'error': 'Account deletion forbidden',
      };

      await expectLater(
        repository.deleteAccount(),
        throwsA(
          predicate(
            (error) => error.toString().contains(
                  'Account deletion forbidden',
                ),
          ),
        ),
      );
    });
  });
}
