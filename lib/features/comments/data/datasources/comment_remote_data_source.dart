import 'package:dio/dio.dart';

import '../models/comment_model.dart';

abstract class CommentRemoteDataSource {
  Future<List<CommentModel>> getComments(int parentId, String type);
  Future<Map<String, dynamic>> createComment(
      int parentId, String type, String body);
  Future<Map<String, dynamic>> updateComment(int commentId, String body);
  Future<Map<String, dynamic>> deleteComment(int commentId);
}

class CommentRemoteDataSourceImpl implements CommentRemoteDataSource {
  final Dio client;

  CommentRemoteDataSourceImpl({required this.client});

  @override
  Future<List<CommentModel>> getComments(int parentId, String type) async {
    final url = _buildUrl(parentId, type);

    final response = await client.get(url);

    final statusCode = response.statusCode ?? 0;
    final data = response.data;

    if (statusCode < 200 || statusCode >= 300) {
      final errorMessage = data is Map && data['error'] != null
          ? data['error'].toString()
          : 'Failed to load comments (HTTP $statusCode)';
      throw Exception(errorMessage);
    }

    if (data is! List) {
      throw FormatException(
        'Expected a JSON list for comments, got ${data.runtimeType}',
      );
    }

    return data.map((item) {
      if (item is! Map) {
        throw FormatException(
            'Expected a comment object, got ${item.runtimeType}');
      }
      return CommentModel.fromJson(Map<String, dynamic>.from(item));
    }).toList();
  }

  @override
  Future<Map<String, dynamic>> createComment(
    int parentId,
    String type,
    String body,
  ) async {
    final url = _buildUrl(parentId, type);

    final response = await client.post(
      url,
      data: {
        'comment': {'body': body}
      },
    );

    return _mutationResponse(
      response,
      operation: 'create',
    );
  }

  @override
  Future<Map<String, dynamic>> updateComment(int commentId, String body) async {
    final url = '/api/v1/comments/$commentId';
    final response = await client.patch(
      url,
      data: {
        'comment': {'body': body}
      },
    );
    return _mutationResponse(
      response,
      operation: 'update',
      allowNoContent: true,
    );
  }

  @override
  Future<Map<String, dynamic>> deleteComment(int commentId) async {
    final url = '/api/v1/comments/$commentId';
    final response = await client.delete(url);
    return _mutationResponse(
      response,
      operation: 'delete',
      allowNoContent: true,
    );
  }

  // ==========================================================================
  // MUTATION RESPONSE CONTRACT
  // ==========================================================================
  Map<String, dynamic> _mutationResponse(
    Response<dynamic> response, {
    required String operation,
    bool allowNoContent = false,
  }) {
    final statusCode = response.statusCode ?? 0;

    // Preserve the original Rails error response for upstream handling.
    if (statusCode < 200 || statusCode >= 300) {
      throw DioException(
        requestOptions: response.requestOptions,
        response: response,
        type: DioExceptionType.badResponse,
        error: 'Failed to $operation comment (HTTP $statusCode)',
      );
    }

    // Successful update/delete may return no response body.
    if (allowNoContent && statusCode == 204) {
      return <String, dynamic>{};
    }

    final data = response.data;

    if (data is! Map) {
      throw FormatException(
        'Unexpected comment $operation response format',
      );
    }

    return Map<String, dynamic>.from(data);
  }

  String _buildUrl(int id, String type) {
    final normalized = type.toLowerCase().trim();

    if (normalized == 'people' || normalized == 'article') {
      return '/api/v1/articles/$id/comments';
    }
    if (normalized == 'animals' || normalized == 'sense') {
      return '/api/v1/senses/$id/comments';
    }
    if (normalized == 'things' || normalized == 'thing') {
      return '/api/v1/things/$id/comments';
    }
    return '/api/v1/articles/$id/comments';
  }
}
