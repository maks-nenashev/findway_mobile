import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/message_model.dart';

class ChatRepository {
  final Dio client;

  ChatRepository({required this.client});

  // ==========================================================
  // HTTP RESPONSE INTEGRITY
  // ==========================================================
  //
  // Dio may allow selected unsuccessful HTTP statuses.
  // Repository methods must independently validate responses.
  //
  void _requireSuccess(Response<dynamic> response) {
    final status = response.statusCode;

    if (status == null || status < 200 || status >= 300) {
      throw DioException(
        requestOptions: response.requestOptions,
        response: response,
        type: DioExceptionType.badResponse,
        message: 'HTTP ${status ?? "unknown"}',
      );
    }
  }

  /// Загружает сообщения диалога с конкретным пользователем.
  Future<List<MessageModel>> getConversation(
    int recipientId,
    String locale,
  ) async {
    try {
      final response = await client.get(
        '/api/v1/messages/$recipientId',
        queryParameters: {'locale': locale},
      );

      _requireSuccess(response);

      final List<dynamic> data = response.data['messages'] ?? [];
      return data.map((m) => MessageModel.fromJson(m)).toList();
    } on DioException catch (e) {
      throw Exception('Failed to load conversation: ${e.message}');
    } catch (e) {
      throw Exception('Failed to load conversation: $e');
    }
  }

  /// Загружает централизованные переводы Rails из уже существующего endpoint.
  /// Если запрос переводов временно не удался, чат всё равно должен открыться:
  /// экран использует fallback-текст, а загрузка сообщений не блокируется.
  Future<Map<String, dynamic>> getTranslations(String locale) async {
    try {
      final response = await client.get(
        '/api/v1/search/new_meta',
        queryParameters: {'locale': locale},
      );

      _requireSuccess(response);

      final data = response.data;
      if (data is Map && data['translations'] is Map) {
        return Map<String, dynamic>.from(data['translations'] as Map);
      }

      debugPrint(
          '[ChatRepository] Translation response has unexpected format.');
      return <String, dynamic>{};
    } catch (e) {
      debugPrint('[ChatRepository] Could not load translations: $e');
      return <String, dynamic>{};
    }
  }

  /// Отправляет новое сообщение.
  Future<MessageModel> sendMessage(
    int recipientId,
    String body,
    String locale,
  ) async {
    try {
      final response = await client.post(
        '/api/v1/messages',
        data: {
          'message': {'recipient_id': recipientId, 'body': body},
          'locale': locale,
        },
      );

      _requireSuccess(response);

      return MessageModel.fromJson(response.data);
    } on DioException catch (e) {
      throw Exception('Failed to send message: ${e.message}');
    } catch (e) {
      throw Exception('Failed to send message: $e');
    }
  }

  /// Удаляет переписку с пользователем.
  Future<void> deleteConversation(int recipientId) async {
    try {
      final response = await client.delete(
        '/api/v1/messages/purge',
        queryParameters: {'recipient_id': recipientId},
      );

      _requireSuccess(response);
    } on DioException catch (e) {
      throw Exception('Failed to delete conversation: ${e.message}');
    } catch (e) {
      throw Exception('Failed to delete conversation: $e');
    }
  }

  /// Получает список диалогов (Inbox).
  Future<List<dynamic>> getInbox(String locale) async {
    try {
      final response = await client.get(
        '/api/v1/messages',
        queryParameters: {'locale': locale},
      );

      _requireSuccess(response);

      return response.data['conversations'] ?? [];
    } on DioException catch (e) {
      throw Exception('Failed to load inbox: ${e.message}');
    } catch (e) {
      throw Exception('Failed to load inbox: $e');
    }
  }

  /// Получает общее количество непрочитанных сообщений.
  Future<int> getTotalUnreadCount() async {
    try {
      final response = await client.get(
        '/api/v1/messages/unread_total',
      );

      _requireSuccess(response);

      if (response.data != null && response.data is Map) {
        final rawValue = response.data['unread_total'];

        final count = int.tryParse(rawValue.toString()) ?? 0;

        // Negative unread counters are invalid.
        return count < 0 ? 0 : count;
      }
      return 0;
    } on DioException catch (e) {
      // 401 Unauthorized — штатное гостевое состояние.
      // Не бросаем исключение, чтобы не ломать фоновый опрос.
      if (e.response?.statusCode == 401) return 0;
      return 0;
    } catch (_) {
      return 0;
    }
  }
}
