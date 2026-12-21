import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/comments/data/datasources/comment_remote_data_source.dart';
import 'package:findway_mobile/features/comments/data/models/comment_model.dart';
import 'package:findway_mobile/features/comments/domain/repositories/comment_repository.dart';
import 'package:findway_mobile/features/comments/presentation/bloc/comments_bloc.dart';
import 'package:findway_mobile/features/comments/presentation/bloc/comments_event.dart';
import 'package:findway_mobile/features/comments/presentation/bloc/comments_state.dart';

// =============================================================================
// ISOLATED REMOTE DATA SOURCE
// =============================================================================

class FakeCommentRemote extends Fake implements CommentRemoteDataSource {
  int calls = 0;
  String? method;

  Map<String, dynamic> arguments = {};

  Object? failure;

  final comments = <CommentModel>[
    const CommentModel(
      id: 101,
      body: 'Test comment',
      username: 'TestUser',
      createdAt: '21.12.2026',
      canEdit: true,
      canDelete: true,
    ),
  ];

  Map<String, dynamic> response = {
    'message': 'Operation successful',
    'warning': 'Server warning',
  };

  void record(
    String name,
    Map<String, dynamic> params,
  ) {
    calls++;
    method = name;
    arguments = params;

    final error = failure;

    if (error != null) {
      throw error;
    }
  }

  @override
  Future<List<CommentModel>> getComments(
    int parentId,
    String type,
  ) async {
    record('getComments', {
      'parentId': parentId,
      'type': type,
    });

    return comments;
  }

  @override
  Future<Map<String, dynamic>> createComment(
    int parentId,
    String type,
    String body,
  ) async {
    record('createComment', {
      'parentId': parentId,
      'type': type,
      'body': body,
    });

    return response;
  }

  @override
  Future<Map<String, dynamic>> updateComment(
    int commentId,
    String body,
  ) async {
    record('updateComment', {
      'commentId': commentId,
      'body': body,
    });

    return response;
  }

  @override
  Future<Map<String, dynamic>> deleteComment(
    int commentId,
  ) async {
    record('deleteComment', {
      'commentId': commentId,
    });

    return response;
  }
}

// =============================================================================
// REPOSITORY AND SERVER ERROR CONTRACTS
// =============================================================================

void main() {
  late FakeCommentRemote remote;
  late CommentRepository repository;

  const timeout = Duration(seconds: 3);

  setUp(() {
    remote = FakeCommentRemote();

    repository = CommentRepository(
      remoteDataSource: remote,
    );
  });

  // ==========================================================================
  // REPOSITORY CONTRACT
  // ==========================================================================

  group('CommentRepository — delegation', () {
    test('Preserves loaded comments and parent context', () async {
      final result = await repository.getComments(
        25,
        'people',
      );

      expect(remote.calls, 1);
      expect(remote.method, 'getComments');

      expect(remote.arguments, {
        'parentId': 25,
        'type': 'people',
      });

      expect(result, same(remote.comments));
    });

    test('Preserves creation parameters and server response', () async {
      final result = await repository.addComment(
        25,
        'animals',
        'New comment',
      );

      expect(remote.calls, 1);
      expect(remote.method, 'createComment');

      expect(remote.arguments, {
        'parentId': 25,
        'type': 'animals',
        'body': 'New comment',
      });

      expect(result, same(remote.response));
      expect(result['warning'], 'Server warning');
    });

    test('Preserves update parameters and response', () async {
      final result = await repository.updateComment(
        101,
        'Updated comment',
      );

      expect(remote.calls, 1);
      expect(remote.method, 'updateComment');

      expect(remote.arguments, {
        'commentId': 101,
        'body': 'Updated comment',
      });

      expect(result, same(remote.response));
    });

    test('Preserves deletion parameters and response', () async {
      final result = await repository.deleteComment(101);

      expect(remote.calls, 1);
      expect(remote.method, 'deleteComment');

      expect(remote.arguments, {
        'commentId': 101,
      });

      expect(result, same(remote.response));
    });
  });

  // ==========================================================================
  // ERROR PROPAGATION
  // ==========================================================================

  group('CommentRepository — error integrity', () {
    final operations = <String, Future<dynamic> Function()>{
      'getComments': () => repository.getComments(
            25,
            'people',
          ),
      'addComment': () => repository.addComment(
            25,
            'people',
            'Comment',
          ),
      'updateComment': () => repository.updateComment(
            101,
            'Updated',
          ),
      'deleteComment': () => repository.deleteComment(101),
    };

    for (final operation in operations.entries) {
      test('${operation.key} preserves original remote error', () async {
        final failure = Exception('Remote failure');

        remote.failure = failure;

        await expectLater(
          operation.value(),
          throwsA(same(failure)),
        );

        expect(remote.calls, 1);
      });
    }
  });

  // ==========================================================================
  // BLOC — SERVER VALIDATION AND MODERATION MESSAGES
  // ==========================================================================

  group('CommentsBloc — Rails error messages', () {
    late CommentsBloc bloc;

    setUp(() {
      bloc = CommentsBloc(
        repository: repository,
        parentId: 25,
        type: 'people',
      );
    });

    tearDown(() async {
      await bloc.close();
    });

    DioException httpError(
      int status,
      Map<String, dynamic> body,
    ) {
      final options = RequestOptions(
        path: '/api/v1/comments/101',
      );

      return DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        response: Response<dynamic>(
          requestOptions: options,
          statusCode: status,
          data: body,
        ),
        error: 'HTTP operation failed ($status)',
      );
    }

    test('Creation preserves Rails validation error list', () async {
      remote.failure = httpError(
        422,
        {
          'errors': [
            'Comment cannot be empty',
            'Content requires correction',
          ],
        },
      );

      final completed = bloc.stream
          .firstWhere(
            (state) => state is CommentsError,
          )
          .timeout(timeout);

      bloc.add(const AddComment('Rejected comment'));

      final state = await completed as CommentsError;

      expect(
        state.message,
        'Comment cannot be empty, Content requires correction',
      );
    });

    test('Update preserves server rejection message', () async {
      remote.failure = httpError(
        422,
        {
          'message': 'Comment was rejected',
        },
      );

      final completed = bloc.stream
          .firstWhere(
            (state) => state is CommentsError,
          )
          .timeout(timeout);

      bloc.add(
        const UpdateComment(
          commentId: 101,
          newBody: 'Rejected update',
        ),
      );

      final state = await completed as CommentsError;

      expect(state.message, 'Comment was rejected');
    });

    test('Delete preserves access denial and rolls back', () async {
      final loaded = bloc.stream
          .firstWhere(
            (state) => state is CommentsLoaded,
          )
          .timeout(timeout);

      bloc.add(const FetchComments());

      await loaded;

      remote.failure = httpError(
        403,
        {
          'error': 'You cannot delete this comment',
        },
      );

      final completed = bloc.stream
          .firstWhere(
            (state) => state is CommentsError,
          )
          .timeout(timeout);

      bloc.add(
        const DeleteComment(commentId: 101),
      );

      final state = await completed as CommentsError;

      await Future<void>.delayed(Duration.zero);

      expect(
        state.message,
        'You cannot delete this comment',
      );

      expect(bloc.state, isA<CommentsLoaded>());

      expect(
        (bloc.state as CommentsLoaded).comments.single.id,
        101,
      );
    });
  });
}
