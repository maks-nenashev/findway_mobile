// =============================================================================
// FILE: lib/features/auth/data/repositories/auth_repository.dart
// PURPOSE: Authentication requests and stable translation keys.
// =============================================================================

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AuthRepository {
  // Invalidates pending authentication responses.
  int _sessionEpoch = 0;

  // Serialize persistent token mutations.
  Future<void> _writes = Future<void>.value();

  Future<void> _queueWrite(
    Future<void> Function() action,
  ) {
    final task = _writes.then((_) => action());

    // A failed operation must not block subsequent operations.
    _writes = task.catchError((Object _) {});

    return task;
  }

  final Dio client;
  final SharedPreferences prefs;

  static const String _tokenKey = 'auth_token';

  // Stable message keys consumed by LoginPage; never return mixed-language text.
  static const String registrationPendingKey =
      'devise.registrations.signed_up_but_unconfirmed';
  static const String invalidCredentialsKey = 'devise.failure.invalid';
  static const String registrationInvalidKey = 'errors.registration.invalid';
  static const String networkErrorKey = 'errors.network';
  static const String serverErrorKey = 'errors.server';
  static const String googleCancelledKey = 'auth.google.cancelled';
  static const String googleTokenMissingKey = 'auth.google.token_missing';
  static const String railsTokenMissingKey = 'auth.token.missing';

  final GoogleSignIn _googleSignIn = GoogleSignIn(
    serverClientId:
        '638564768429-ihlalhtln64ok2unfp4f0k6ldloh0ese.apps.googleusercontent.com',
    scopes: ['email', 'profile'],
  );

  AuthRepository({
    required this.client,
    required this.prefs,
  });

  Future<String> register(
    String username,
    String email,
    String password,
    String passwordConfirmation,
    bool termsAccepted,
  ) async {
    final epoch = _sessionEpoch;
    try {
      final response = await client.post(
        '/users.json',
        data: {
          'user': {
            'username': username.trim(),
            'email': email.trim(),
            'password': password,
            'password_confirmation': passwordConfirmation,
            'terms_accepted': termsAccepted,
          },
        },
      );

      debugPrint(
        '[AuthRepository] Registration response: '
        'status=${response.statusCode}',
      );

      final status = response.statusCode ?? 0;
      if (status >= 200 && status < 300) {
        await _saveTokenFromResponse(response, epoch);
        return registrationPendingKey;
      }

      throw Exception(_keyForStatus(status, registration: true));
    } on DioException catch (e) {
      debugPrint(
        '[AuthRepository] Registration failed: '
        '${e.response?.statusCode}',
      );
      throw Exception(_keyForStatus(
        e.response?.statusCode,
        registration: true,
        noResponse: e.response == null,
      ));
    } catch (e) {
      debugPrint('[AuthRepository] Registration failed: $e');
      rethrow;
    }
  }

  Future<void> login(String email, String password) async {
    final epoch = _sessionEpoch;
    try {
      final response = await client.post(
        '/api/v1/auth/login',
        data: {
          'email': email.trim(),
          'password': password,
        },
      );

      final status = response.statusCode ?? 0;
      if (status != 200 && status != 201) {
        throw Exception(_keyForStatus(status));
      }

      // Validate the token received in this specific response.
      if (!await _saveTokenFromResponse(response, epoch)) {
        throw Exception(railsTokenMissingKey);
      }

      debugPrint('[AuthRepository] Email login succeeded');
    } on DioException catch (e) {
      debugPrint(
        '[AuthRepository] Login failed: ${e.response?.statusCode}',
      );
      throw Exception(_keyForStatus(
        e.response?.statusCode,
        noResponse: e.response == null,
      ));
    }
  }

  Future<void> loginWithGoogle() async {
    final epoch = _sessionEpoch;
    try {
      debugPrint('[AuthRepository] Starting Google Sign-In');

      final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();

      if (googleUser == null) {
        throw Exception(googleCancelledKey);
      }

      debugPrint('[AuthRepository] Google account selected');

      final GoogleSignInAuthentication googleAuth =
          await googleUser.authentication;
      final String? idToken = googleAuth.idToken;

      if (idToken == null || idToken.isEmpty) {
        throw Exception(googleTokenMissingKey);
      }

      final response = await client.post(
        '/api/v1/auth/google',
        data: {'id_token': idToken},
      );

      final status = response.statusCode ?? 0;
      if (status != 200 && status != 201) {
        throw Exception(_keyForStatus(status));
      }

      // Preserve existing Rails-token storage behavior.
      // Validate the token received in this specific response.
      if (!await _saveTokenFromResponse(response, epoch)) {
        throw Exception(railsTokenMissingKey);
      }

      debugPrint('[AuthRepository] Google authentication succeeded');
    } catch (e, stackTrace) {
      debugPrint('[AuthRepository] Google authentication failed: $e');
      debugPrintStack(stackTrace: stackTrace);
      rethrow;
    }
  }

  Future<bool> _saveTokenFromResponse(
    Response response,
    int epoch,
  ) async {
    if (epoch != _sessionEpoch) return false;
    final dynamic body = response.data;
    String? token;

    if (body is Map && body['token'] != null) {
      token = body['token'].toString().trim();
    }

    if (token == null || token.isEmpty) {
      final header = response.headers.value('Authorization');
      if (header != null && header.trim().isNotEmpty) {
        token = header
            .replaceFirst(
              RegExp(r'^Bearer\s+', caseSensitive: false),
              '',
            )
            .trim();
      }
    }

    // A previous session must never validate a new login.
    if (token == null || token.isEmpty) {
      return false;
    }

    // Confirm that the current token was stored successfully.
    final value = token;

    var saved = false;

    await _queueWrite(() async {
      if (epoch != _sessionEpoch) return;

      saved = await prefs.setString(_tokenKey, value);
    });

    if (epoch != _sessionEpoch) return false;

    if (!saved) {
      throw Exception(serverErrorKey);
    }

    debugPrint('[AuthRepository] Rails auth token saved');

    return true;
  }

  String _keyForStatus(
    int? status, {
    bool registration = false,
    bool noResponse = false,
  }) {
    if (noResponse) return networkErrorKey;
    if (status == 401 || status == 403) return invalidCredentialsKey;
    if (status == 422) {
      return registration ? registrationInvalidKey : invalidCredentialsKey;
    }
    return serverErrorKey;
  }

  Future<void> logout() async {
    _sessionEpoch++;
    try {
      await client.delete('/api/v1/auth/logout');
    } catch (_) {
      // Игнорируем сетевые ошибки при отзыве токена на сервере.
    }
    try {
      await _googleSignIn.signOut();
    } catch (_) {
      // Игнорируем ошибки Google SDK при сбросе кэша аккаунта.
    }
    await clearToken();
  }

  Future<void> clearToken() async {
    _sessionEpoch++;

    await _queueWrite(() async {
      await prefs.remove(_tokenKey);
    });
  }

  // Check and invalidate credentials inside the same
  // serialized storage operation.
  Future<bool> clearTokenIfMatches(String expectedToken) async {
    final expected = expectedToken.trim();

    if (expected.isEmpty) return false;

    bool cleared = false;

    await _queueWrite(() async {
      final current = prefs.getString(_tokenKey)?.trim();

      if (current != expected) return;

      _sessionEpoch++;

      await prefs.remove(_tokenKey);

      cleared = true;
    });

    return cleared;
  }

  Future<bool> hasValidToken() async {
    final token = prefs.getString(_tokenKey);
    return token != null && token.trim().isNotEmpty;
  }
}
