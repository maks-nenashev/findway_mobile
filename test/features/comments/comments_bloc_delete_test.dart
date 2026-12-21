import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/comments/data/models/comment_model.dart';
import 'package:findway_mobile/features/comments/domain/repositories/comment_repository.dart';
import 'package:findway_mobile/features/comments/presentation/bloc/comments_bloc.dart';
import 'package:findway_mobile/features/comments/presentation/bloc/comments_event.dart';
import 'package:findway_mobile/features/comments/presentation/bloc/comments_state.dart';

// =============================================================================
// ISOLATED COMMENT SERVER
// =============================================================================

CommentModel model(int id) {
  return CommentModel(
    id: id,
    body: 'Comment $id',
    username: 'TestUser',
    createdAt: '21.12.2026',
    canEdit: true,
    canDelete: true,
  );
}

class FakeDeleteRepository extends Fake implements CommentRepository {
  int fetchCalls = 0;
  int deleteCalls = 0;

  final deletedIds = <int>[];

  final serverComments = <CommentModel>[
    model(101),
    model(202),
    model(303),
  ];

  final pendingDeletes = <int, Completer<Map<String, dynamic>>>{};

  Completer<List<CommentModel>>? delayedFetch;

  final fetchCompleters = <Completer<List<CommentModel>>>[];

  @override
  Future<List<CommentModel>> getComments(
    int parentId,
    String type,
  ) async {
    fetchCalls++;

    final delayed = delayedFetch;

    if (delayed != null) {
      delayedFetch = null;
      fetchCompleters.add(delayed);

      return delayed.future;
    }

    return List<CommentModel>.from(serverComments);
  }

  @override
  Future<Map<String, dynamic>> deleteComment(int id) async {
    deleteCalls++;
    deletedIds.add(id);

    final pending = pendingDeletes[id];

    final response = pending != null
        ? await pending.future
        : <String, dynamic>{
            'message': 'Comment deleted',
          };

    serverComments.removeWhere(
      (comment) => comment.id == id,
    );

    return response;
  }

  Completer<Map<String, dynamic>> deferDelete(int id) {
    final completer = Completer<Map<String, dynamic>>();

    pendingDeletes[id] = completer;

    return completer;
  }
}

// =============================================================================
// OPTIMISTIC DELETE REGRESSION TESTS
// =============================================================================

void main() {
  late FakeDeleteRepository repository;
  late CommentsBloc bloc;

  const timeout = Duration(seconds: 3);

  Future<void> flush() async {
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }

  List<int> currentIds() {
    expect(
      bloc.state,
      isA<CommentsLoaded>(),
      reason: 'Comments list must remain available',
    );

    return (bloc.state as CommentsLoaded)
        .comments
        .map((comment) => comment.id)
        .toList();
  }

  setUp(() async {
    repository = FakeDeleteRepository();

    bloc = CommentsBloc(
      repository: repository,
      parentId: 25,
      type: 'people',
    );

    final loaded = bloc.stream
        .firstWhere(
          (state) => state is CommentsLoaded,
        )
        .timeout(timeout);

    bloc.add(const FetchComments());

    await loaded;
  });

  tearDown(() async {
    for (final pending in repository.pendingDeletes.values) {
      if (!pending.isCompleted) {
        pending.complete({
          'message': 'Comment deleted',
        });
      }
    }

    for (final pending in repository.fetchCompleters) {
      if (!pending.isCompleted) {
        pending.complete(
          List<CommentModel>.from(repository.serverComments),
        );
      }
    }

    await bloc.close();
  });

  // ==========================================================================
  // SUCCESSFUL DELETE
  // ==========================================================================

  group('CommentsBloc Delete — successful operation', () {
    test('Successful deletion removes correct comment', () async {
      final success = bloc.stream
          .firstWhere(
            (state) => state is CommentActionSuccess,
          )
          .timeout(timeout);

      bloc.add(
        const DeleteComment(commentId: 101),
      );

      final result = await success as CommentActionSuccess;

      await flush();

      expect(result.success, 'Comment deleted');

      expect(repository.deleteCalls, 1);
      expect(repository.deletedIds, [101]);

      expect(currentIds(), [202, 303]);
    });

    test('Comment disappears before server response', () async {
      final pending = repository.deferDelete(101);

      bloc.add(
        const DeleteComment(commentId: 101),
      );

      await flush();

      final optimisticIds = currentIds();

      pending.complete({
        'message': 'Comment deleted',
      });

      await flush();

      expect(optimisticIds, [202, 303]);
      expect(currentIds(), [202, 303]);
    });

    test('Optimistic deletion preserves previous state snapshot', () async {
      final previous = bloc.state as CommentsLoaded;

      bloc.add(
        const DeleteComment(commentId: 101),
      );

      await flush();

      expect(
        previous.comments.map((comment) => comment.id).toList(),
        [101, 202, 303],
      );

      expect(currentIds(), [202, 303]);
    });
  });

  // ==========================================================================
  // ROLLBACK
  // ==========================================================================

  group('CommentsBloc Delete — rollback', () {
    test('Failed deletion restores list and preserves error notification',
        () async {
      final pending = repository.deferDelete(101);

      final error = bloc.stream
          .firstWhere(
            (state) => state is CommentsError,
          )
          .timeout(timeout);

      bloc.add(
        const DeleteComment(commentId: 101),
      );

      await flush();

      expect(currentIds(), [202, 303]);

      pending.completeError(
        Exception('Delete failed'),
      );

      final result = await error as CommentsError;

      await flush();

      expect(result.message, contains('Delete failed'));
      expect(currentIds(), [101, 202, 303]);
    });
  });

  // ==========================================================================
  // CONCURRENCY — DUPLICATE DELETE
  // ==========================================================================

  group('CommentsBloc Delete — concurrency', () {
    test('Pending deletion cannot execute twice', () async {
      final pending = repository.deferDelete(101);

      bloc.add(
        const DeleteComment(commentId: 101),
      );

      await flush();

      bloc.add(
        const DeleteComment(commentId: 101),
      );

      await flush();

      pending.complete({
        'message': 'Comment deleted',
      });

      await flush();

      expect(repository.deleteCalls, 1);
      expect(currentIds(), [202, 303]);
    });

    test('Reverse completion order cannot restore deleted comments', () async {
      final first = repository.deferDelete(101);
      final second = repository.deferDelete(202);

      bloc.add(
        const DeleteComment(commentId: 101),
      );

      await flush();

      bloc.add(
        const DeleteComment(commentId: 202),
      );

      await flush();

      // The second operation completes first.
      second.complete({
        'message': 'Second comment deleted',
      });

      await flush();

      first.complete({
        'message': 'First comment deleted',
      });

      await flush();

      expect(repository.deleteCalls, 2);

      expect(
        currentIds(),
        [303],
        reason: 'An older mutation restored a deleted comment',
      );
    });

    test('Failed deletion rolls back only the failed operation', () async {
      final first = repository.deferDelete(101);
      final second = repository.deferDelete(202);

      bloc.add(
        const DeleteComment(commentId: 101),
      );

      await flush();

      bloc.add(
        const DeleteComment(commentId: 202),
      );

      await flush();

      // Comment 202 is successfully deleted.
      second.complete({
        'message': 'Comment deleted',
      });

      await flush();

      // Comment 101 must be restored independently.
      first.completeError(
        Exception('Delete failed'),
      );

      await flush();

      expect(
        currentIds(),
        [101, 303],
        reason: 'Rollback must not restore successfully deleted comments',
      );
    });
  });

  // ==========================================================================
  // STALE FETCH DURING OPTIMISTIC DELETE
  // ==========================================================================

  group('CommentsBloc Delete — stale fetch protection', () {
    test('Late fetch cannot restore a successfully deleted comment', () async {
      final oldSnapshot = List<CommentModel>.from(
        repository.serverComments,
      );

      final deletion = repository.deferDelete(101);

      bloc.add(
        const DeleteComment(commentId: 101),
      );

      await flush();

      final fetchResponse = Completer<List<CommentModel>>();

      repository.delayedFetch = fetchResponse;

      bloc.add(const FetchComments());

      await flush();

      deletion.complete({
        'message': 'Comment deleted',
      });

      await flush();

      // Server response captured before deletion completed.
      fetchResponse.complete(oldSnapshot);

      await flush();

      expect(
        currentIds(),
        [202, 303],
        reason: 'Stale GET restored a successfully deleted comment',
      );
    });
  });
}
