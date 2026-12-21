import 'package:dio/dio.dart';
import '../../../../core/localization/locale_policy.dart';
import '../models/dashboard_model.dart';

class ProfileRepository {
  final Dio client;

  ProfileRepository({required this.client});

  Future<DashboardModel> getDashboard({required String locale}) async {
    final cleanLocale = LocalePolicy.normalize(
      locale,
      allowRegionalFallback: true,
    );
    final response = await client.get(
      '/api/v1/dashboard',
      queryParameters: {
        'locale': cleanLocale,
      },
    );

    if (response.statusCode == 200 && response.data != null) {
      return DashboardModel.fromJson(response.data as Map<String, dynamic>);
    } else {
      throw Exception('Failed to load profile dashboard');
    }
  }

  Future<String?> uploadAvatar(String filePath) async {
    try {
      final fileName = filePath.split(RegExp(r'[/\\]')).last;
      final formData = FormData.fromMap({
        'avatar': await MultipartFile.fromFile(
          filePath,
          filename: fileName,
        ),
      });

      final response = await client.patch(
        '/api/v1/profile/avatar',
        data: formData,
        options: Options(contentType: 'multipart/form-data'),
      );

      final dynamic body = response.data;
      if (response.statusCode == 200 && body is Map) {
        return body['avatar_url']?.toString();
      }

      throw Exception(
        _responseErrorMessage(
          response.data,
          'Failed to update avatar',
        ),
      );
    } catch (e) {
      throw Exception(_extractErrorMessage(e, 'Failed to update avatar'));
    }
  }

  Future<String?> resetAvatar() async {
    try {
      final response = await client.delete('/api/v1/profile/avatar');

      // HTTP 204 confirms a successful reset without an avatar URL.
      if (response.statusCode == 204) {
        return null;
      }

      final dynamic body = response.data;
      if (response.statusCode == 200 && body is Map) {
        return body['avatar_url']?.toString();
      }

      throw Exception(
        _responseErrorMessage(
          response.data,
          'Failed to reset avatar',
        ),
      );
    } catch (e) {
      throw Exception(_extractErrorMessage(e, 'Failed to reset avatar'));
    }
  }

  Future<void> deleteAccount() async {
    try {
      final response = await client.delete('/api/v1/auth/account');
      final status = response.statusCode ?? 0;

      if (status == 200 || status == 204) {
        return;
      }

      throw Exception(
        _responseErrorMessage(
          response.data,
          'Failed to delete account',
        ),
      );
    } catch (e) {
      throw Exception(_extractErrorMessage(e, 'Failed to delete account'));
    }
  }

  // Preserve user-facing messages in HTTP responses accepted by Dio.
  String _responseErrorMessage(
    dynamic body,
    String fallback,
  ) {
    if (body is Map) {
      final message = body['error'];

      if (message is String && message.trim().isNotEmpty) {
        return message.trim();
      }
    }

    return fallback;
  }

  String _extractErrorMessage(Object error, String fallback) {
    if (error is DioException) {
      final dynamic body = error.response?.data;
      if (body is Map && body['error'] != null) {
        return body['error'].toString();
      }
    }
    final raw = error.toString().replaceFirst('Exception: ', '');
    return raw.isNotEmpty ? raw : fallback;
  }
}
