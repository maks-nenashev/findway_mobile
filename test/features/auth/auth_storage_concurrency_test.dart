import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:findway_mobile/features/auth/data/repositories/auth_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Late Rails response must not restore cleared token',
    () async {
      SharedPreferences.setMockInitialValues({
        'auth_token': 'previous-session-token',
      });

      final prefs = await SharedPreferences.getInstance();

      final dio = Dio(
        BaseOptions(baseUrl: 'https://findway.test'),
      );

      final requestStarted = Completer<void>();
      final responseReady = Completer<void>();

      addTearDown(() {
        if (!responseReady.isCompleted) {
          responseReady.complete();
        }

        dio.close(force: true);
      });

      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            requestStarted.complete();

            await responseReady.future;

            handler.resolve(
              Response<dynamic>(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'token': 'delayed-rails-token',
                },
              ),
            );
          },
        ),
      );

      final repository = AuthRepository(
        client: dio,
        prefs: prefs,
      );

      final login = repository.login(
        'user@example.test',
        'test-password',
      );

      final rejected = expectLater(
        login,
        throwsA(
          predicate(
            (error) => error.toString().contains(
                  AuthRepository.railsTokenMissingKey,
                ),
          ),
        ),
      );

      await requestStarted.future.timeout(
        const Duration(seconds: 3),
      );

      // Завершаем сессию до получения HTTP-ответа.
      await repository.clearToken();

      expect(prefs.getString('auth_token'), isNull);

      // Сервер возвращает запоздалый токен.
      responseReady.complete();

      await rejected;

      // Старый запрос не должен восстановить сессию.
      expect(prefs.getString('auth_token'), isNull);
      expect(await repository.hasValidToken(), isFalse);
    },
  );
}
