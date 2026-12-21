import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/comments/data/models/comment_model.dart';
import 'package:findway_mobile/features/comments/domain/repositories/comment_repository.dart';
import 'package:findway_mobile/features/comments/presentation/bloc/comments_bloc.dart';
import 'package:findway_mobile/features/comments/presentation/bloc/comments_event.dart';
import 'package:findway_mobile/features/comments/presentation/bloc/comments_state.dart';

// =============================================================================
// ISOLATED COMMENT REPOSITORY
// =============================================================================

CommentModel model(int id, {String body = 'Test comment'}) {
  return CommentModel(
    id: id,
    body: body,
    username: 'TestUser',
    createdAt: '21.12.2026',
    canEdit: true,
    canDelete: true,
  );
}

class FakeCommentRepository extends Fake implements CommentRepository {
  int fetchCalls = 0;
  int addCalls = 0;
  int updateCalls = 0;

  int? lastParentId;
  String? lastType;
  String? lastBody;
  int? lastCommentId;

  List<CommentModel> comments = [model(101)];

  Object? fetchFailure;
  Object? addFailure;
  Object? updateFailure;

  final pendingFetches = <Completer<List<CommentModel>>>[];

  Completer<Map<String, dynamic>>? pendingAdd;
  Completer<Map<String, dynamic>>? pendingUpdate;

  Map<String, dynamic> addResponse = {
    'message': 'Comment created',
  };

  Map<String, dynamic> updateResponse = {
    'message': 'Comment updated',
  };

  @override
  Future<List<CommentModel>> getComments(
    int parentId,
    String type,
  ) async {
    fetchCalls++;

    lastParentId = parentId;
    lastType = type;

    final failure = fetchFailure;

    if (failure != null) {
      throw failure;
    }

    if (pendingFetches.isNotEmpty) {
      return pendingFetches.removeAt(0).future;
    }

    return comments;
  }

  @override
  Future<Map<String, dynamic>> addComment(
    int parentId,
    String type,
    String body,
  ) async {
    addCalls++;

    lastParentId = parentId;
    lastType = type;
    lastBody = body;

    final failure = addFailure;

    if (failure != null) {
      throw failure;
    }

    if (pendingAdd != null) {
      return pendingAdd!.future;
    }

    return addResponse;
  }

  @override
  Future<Map<String, dynamic>> updateComment(
    int id,
    String body,
  ) async {
    updateCalls++;

    lastCommentId = id;
    lastBody = body;

    final failure = updateFailure;

    if (failure != null) {
      throw failure;
    }

    if (pendingUpdate != null) {
      return pendingUpdate!.future;
    }

    return updateResponse;
  }
}

// =============================================================================
// COMMENTS BLOC REGRESSION TESTS
// =============================================================================

void main() {
  late FakeCommentRepository repository;
  late CommentsBloc bloc;

  const timeout = Duration(seconds: 3);

  setUp(() {
    repository = FakeCommentRepository();

    bloc = CommentsBloc(
      repository: repository,
      parentId: 25,
      type: 'people',
    );
  });

  tearDown(() async {
    final pendingAdd = repository.pendingAdd;
    final pendingUpdate = repository.pendingUpdate;

    if (pendingAdd != null && !pendingAdd.isCompleted) {
      pendingAdd.complete({'message': 'Created'});
    }

    if (pendingUpdate != null && !pendingUpdate.isCompleted) {
      pendingUpdate.complete({'message': 'Updated'});
    }

    await bloc.close();
  });

  Future<CommentsState> fetch() {
    final completed = bloc.stream
        .firstWhere(
          (state) => state is CommentsLoaded || state is CommentsError,
        )
        .timeout(timeout);

    bloc.add(const FetchComments());

    return completed;
  }

  Future<void> flush() async {
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }

  // ==========================================================================
  // INITIALIZATION AND FETCH
  // ==========================================================================

  group('CommentsBloc — loading', () {
    test('Initial state performs no request', () {
      expect(bloc.state, isA<CommentsInitial>());
      expect(repository.fetchCalls, 0);
    });

    test('Fetch emits Loading and Loaded', () async {
      final states = bloc.stream.take(2).toList().timeout(timeout);

      bloc.add(const FetchComments());

      final result = await states;

      expect(result[0], isA<CommentsLoading>());
      expect(result[1], isA<CommentsLoaded>());
    });

    test('Parent ID and category reach repository', () async {
      await fetch();

      expect(repository.fetchCalls, 1);
      expect(repository.lastParentId, 25);
      expect(repository.lastType, 'people');
    });

    test('Loaded comments are preserved', () async {
      final state = await fetch() as CommentsLoaded;

      expect(state.comments.single.id, 101);
      expect(state.comments.single.body, 'Test comment');
    });

    test('Empty comments list is valid', () async {
      repository.comments = [];

      final state = await fetch() as CommentsLoaded;

      expect(state.comments, isEmpty);
    });

    test('Fetch failure emits CommentsError', () async {
      repository.fetchFailure = Exception('Network failure');

      expect(await fetch(), isA<CommentsError>());
    });

    test('Successful retry after fetch failure', () async {
      repository.fetchFailure = Exception('Temporary error');

      expect(await fetch(), isA<CommentsError>());

      repository.fetchFailure = null;

      expect(await fetch(), isA<CommentsLoaded>());
    });
  });

  // ==========================================================================
  // COMMENT CREATION
  // ==========================================================================

  group('CommentsBloc — add comment', () {
    test('Creation preserves message and triggers one refresh', () async {
      repository.addResponse = {
        'message': 'Comment created',
      };

      final states = bloc.stream.take(3).toList().timeout(timeout);

      bloc.add(const AddComment('New comment'));

      final result = await states;

      expect(result[0], isA<CommentActionSuccess>());

      expect(
        (result[0] as CommentActionSuccess).success,
        'Comment created',
      );

      expect(result[1], isA<CommentsLoading>());
      expect(result[2], isA<CommentsLoaded>());

      expect(repository.addCalls, 1);
      expect(repository.fetchCalls, 1);
      expect(repository.lastParentId, 25);
      expect(repository.lastType, 'people');
      expect(repository.lastBody, 'New comment');
    });

    test('Moderation warning is preserved', () async {
      repository.addResponse = {
        'message': 'Comment submitted',
        'warning': 'Content requires review',
      };

      final completed = bloc.stream
          .firstWhere(
            (state) => state is CommentActionSuccess,
          )
          .timeout(timeout);

      bloc.add(const AddComment('Moderated comment'));

      final state = await completed as CommentActionSuccess;

      expect(state.success, 'Comment submitted');
      expect(state.warning, 'Content requires review');
    });

    test('Legacy success message remains supported', () async {
      repository.addResponse = {
        'success': 'Legacy confirmation',
      };

      final completed = bloc.stream
          .firstWhere(
            (state) => state is CommentActionSuccess,
          )
          .timeout(timeout);

      bloc.add(const AddComment('Comment'));

      final state = await completed as CommentActionSuccess;

      expect(state.success, 'Legacy confirmation');
    });

    test('Failed creation does not trigger a refresh', () async {
      repository.addFailure = Exception('Creation failed');

      final completed = bloc.stream
          .firstWhere(
            (state) => state is CommentsError,
          )
          .timeout(timeout);

      bloc.add(const AddComment('Comment'));

      expect(await completed, isA<CommentsError>());

      expect(repository.addCalls, 1);
      expect(repository.fetchCalls, 0);
    });
  });

  // ==========================================================================
  // COMMENT UPDATE
  // ==========================================================================

  group('CommentsBloc — update comment', () {
    test('Update preserves arguments and triggers one refresh', () async {
      final states = bloc.stream.take(3).toList().timeout(timeout);

      bloc.add(
        const UpdateComment(
          commentId: 101,
          newBody: 'Updated comment',
        ),
      );

      final result = await states;

      expect(result[0], isA<CommentActionSuccess>());
      expect(result[1], isA<CommentsLoading>());
      expect(result[2], isA<CommentsLoaded>());

      expect(repository.updateCalls, 1);
      expect(repository.fetchCalls, 1);
      expect(repository.lastCommentId, 101);
      expect(repository.lastBody, 'Updated comment');
    });

    test('Update preserves moderation warning', () async {
      repository.updateResponse = {
        'message': 'Comment updated',
        'warning': 'Review required',
      };

      final completed = bloc.stream
          .firstWhere(
            (state) => state is CommentActionSuccess,
          )
          .timeout(timeout);

      bloc.add(
        const UpdateComment(
          commentId: 101,
          newBody: 'Updated',
        ),
      );

      final state = await completed as CommentActionSuccess;

      expect(state.success, 'Comment updated');
      expect(state.warning, 'Review required');
    });

    test('Failed update does not trigger a refresh', () async {
      repository.updateFailure = Exception('Update failed');

      final completed = bloc.stream
          .firstWhere(
            (state) => state is CommentsError,
          )
          .timeout(timeout);

      bloc.add(
        const UpdateComment(
          commentId: 101,
          newBody: 'Updated',
        ),
      );

      expect(await completed, isA<CommentsError>());
      expect(repository.updateCalls, 1);
      expect(repository.fetchCalls, 0);
    });
  });

  // ==========================================================================
  // CONCURRENCY — FETCH RESPONSE INTEGRITY
  // ==========================================================================

  group('CommentsBloc — fetch concurrency', () {
    test('Late fetch cannot overwrite newer comments', () async {
      final first = Completer<List<CommentModel>>();
      final second = Completer<List<CommentModel>>();

      repository.pendingFetches.addAll([first, second]);

      bloc.add(const FetchComments());
      await flush();

      bloc.add(const FetchComments());
      await flush();

      second.complete([model(202)]);
      await flush();

      first.complete([model(101)]);
      await flush();

      expect(repository.fetchCalls, 2);

      final state = bloc.state as CommentsLoaded;

      expect(
        state.comments.single.id,
        202,
        reason: 'Delayed response overwrote newer comments',
      );
    });

    test('Late fetch error cannot replace newer comments', () async {
      final first = Completer<List<CommentModel>>();
      final second = Completer<List<CommentModel>>();

      repository.pendingFetches.addAll([first, second]);

      bloc.add(const FetchComments());
      await flush();

      bloc.add(const FetchComments());
      await flush();

      second.complete([model(202)]);
      await flush();

      first.completeError(
        Exception('Delayed network failure'),
      );

      await flush();

      expect(bloc.state, isA<CommentsLoaded>());

      final state = bloc.state as CommentsLoaded;

      expect(state.comments.single.id, 202);
    });
  });

  // ==========================================================================
  // CONCURRENCY — DUPLICATE MUTATIONS
  // ==========================================================================

  group('CommentsBloc — duplicate request protection', () {
    test('Comment creation can retry after failure', () async {
      repository.addFailure = Exception('Temporary error');

      final failed = bloc.stream
          .firstWhere(
            (state) => state is CommentsError,
          )
          .timeout(timeout);

      bloc.add(const AddComment('Retry comment'));

      await failed;

      repository.addFailure = null;

      final completed = bloc.stream
          .firstWhere(
            (state) => state is CommentsLoaded,
          )
          .timeout(timeout);

      bloc.add(const AddComment('Retry comment'));

      await completed;

      expect(repository.addCalls, 2);
      expect(bloc.state, isA<CommentsLoaded>());
    });

    test('Comment update can retry after failure', () async {
      repository.updateFailure = Exception('Temporary error');

      const event = UpdateComment(
        commentId: 101,
        newBody: 'Updated',
      );

      final failed = bloc.stream
          .firstWhere(
            (state) => state is CommentsError,
          )
          .timeout(timeout);

      bloc.add(event);

      await failed;

      repository.updateFailure = null;

      final completed = bloc.stream
          .firstWhere(
            (state) => state is CommentsLoaded,
          )
          .timeout(timeout);

      bloc.add(event);

      await completed;

      expect(repository.updateCalls, 2);
      expect(bloc.state, isA<CommentsLoaded>());
    });

    test('Pending comment creation prevents duplicate submission', () async {
      repository.pendingAdd = Completer<Map<String, dynamic>>();

      bloc.add(const AddComment('New comment'));
      await flush();

      bloc.add(const AddComment('New comment'));
      await flush();

      repository.pendingAdd!.complete({
        'message': 'Created',
      });

      await flush();

      expect(repository.addCalls, 1);
    });

    test('Pending update prevents duplicate update', () async {
      repository.pendingUpdate = Completer<Map<String, dynamic>>();

      const event = UpdateComment(
        commentId: 101,
        newBody: 'Updated',
      );

      bloc.add(event);
      await flush();

      bloc.add(event);
      await flush();

      repository.pendingUpdate!.complete({
        'message': 'Updated',
      });

      await flush();

      expect(repository.updateCalls, 1);
    });
  });
}
