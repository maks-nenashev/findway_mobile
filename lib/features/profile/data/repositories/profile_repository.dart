import 'package:dio/dio.dart';
import '../models/dashboard_model.dart';

class ProfileRepository {
  final Dio client;

  ProfileRepository({required this.client});

  Future<DashboardModel> getDashboard({required String locale}) async {
    final cleanLocale = locale.trim().toLowerCase().split(RegExp('[-_]')).first;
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

  Future<void> deleteAccount() async {
    final response = await client.delete('/api/v1/auth/account');
    final status = response.statusCode ?? 0;

    if (status == 200 || status == 204) {
      return;
    }

    final dynamic body = response.data;
    if (body is Map && body['error'] != null) {
      throw Exception(body['error'].toString());
    }

    throw Exception('Failed to delete account');
  }
}