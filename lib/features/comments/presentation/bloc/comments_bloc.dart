import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:dio/dio.dart' show DioException;
import 'comments_event.dart';
import 'comments_state.dart';
import '../../data/models/comment_model.dart';
import '../../domain/repositories/comment_repository.dart';

class CommentsBloc extends Bloc<CommentsEvent, CommentsState> {
  final CommentRepository repository;
  final int parentId;
  final String type;

  // Fetch responses are accepted only from the latest request.
  int _fetchRequestId = 0;

  // Protect individual mutations from duplicate concurrent execution.
  final Set<String> _pendingCommentBodies = {};
  final Set<int> _updatingCommentIds = {};

  // Shared cache prevents concurrent mutations from restoring old snapshots.
  List<CommentModel>? _commentsCache;

  // Pending deletions remain hidden until their requests complete.
  final Set<int> _deletingCommentIds = {};

  List<CommentModel> _visibleComments() {
    return (_commentsCache ?? <CommentModel>[])
        .where(
          (comment) => !_deletingCommentIds.contains(comment.id),
        )
        .toList();
  }

  // Preserve user-facing Rails validation and access-denial messages.
  // Keep the existing fallback for unrelated failures.
  String _resolveErrorMessage(Object error) {
    if (error is DioException) {
      final statusCode = error.response?.statusCode;

      if (statusCode == 403 || statusCode == 422) {
        final data = error.response?.data;

        if (data is Map) {
          final errors = data['errors'];

          if (errors is List) {
            final messages = errors
                .whereType<String>()
                .map((message) => message.trim())
                .where((message) => message.isNotEmpty)
                .toList();

            if (messages.isNotEmpty) {
              return messages.join(', ');
            }
          }

          for (final key in ['error', 'message']) {
            final value = data[key];

            if (value is String && value.trim().isNotEmpty) {
              return value.trim();
            }
          }
        }
      }
    }

    return error.toString();
  }

  CommentsBloc({
    required this.repository,
    required this.parentId,
    required this.type,
  }) : super(CommentsInitial()) {
    /// ==============================
    /// FETCH
    /// ==============================
    on<FetchComments>((event, emit) async {
      final requestId = ++_fetchRequestId;

      emit(CommentsLoading());

      try {
        final comments = await repository.getComments(parentId, type);

        // Ignore outdated successful responses.
        if (requestId != _fetchRequestId || emit.isDone) return;

        _commentsCache = List<CommentModel>.from(comments);

        // A refresh must not expose comments pending deletion.
        emit(CommentsLoaded(_visibleComments()));
      } catch (e) {
        // Ignore outdated errors as well.
        if (requestId != _fetchRequestId || emit.isDone) return;

        emit(CommentsError(_resolveErrorMessage(e)));
      }
    });

    /// ==============================
    /// ADD
    /// ==============================
    on<AddComment>((event, emit) async {
      // Reject a duplicate mutation while its request is pending.
      final operationKey = event.body;

      if (!_pendingCommentBodies.add(operationKey)) return;

      try {
        final response = await repository.addComment(
          parentId,
          type,
          event.body,
        );

        // ✅ Ищем message от бэкенда. Fallback на success, если репо мапит странно.
        emit(CommentActionSuccess(
          success: (response['message'] ?? response['success'])?.toString(),
          warning: response['warning']?.toString(),
        ));

        // Перезагружаем комментарии (UI сбросится в Loading, но SnackBar уже вызван)
        add(const FetchComments());
      } catch (e) {
        emit(CommentsError(_resolveErrorMessage(e)));
      } finally {
        // Always release the operation after success or failure.
        _pendingCommentBodies.remove(operationKey);
      }
    });

    /// ==============================
    /// DELETE
    /// ==============================
    on<DeleteComment>((event, emit) async {
      final commentId = event.commentId;

      final cache = _commentsCache;

      if (cache == null) return;

      // Reject duplicate operations for the same comment.
      if (_deletingCommentIds.contains(commentId)) return;

      final originalIndex = cache.indexWhere(
        (comment) => comment.id == commentId,
      );

      if (originalIndex < 0) return;

      final originalComment = cache[originalIndex];

      _deletingCommentIds.add(commentId);

      // Invalidate GET requests started before this mutation.
      _fetchRequestId++;

      // Optimistic UI uses the shared cache, not a local list snapshot.
      emit(CommentsLoaded(_visibleComments()));

      bool deleted = false;

      try {
        final response = await repository.deleteComment(commentId);

        // Apply success to the latest shared cache.
        _commentsCache?.removeWhere(
          (comment) => comment.id == commentId,
        );

        deleted = true;

        if (!emit.isDone) {
          emit(
            CommentActionSuccess(
              success: (response['message'] ?? response['success'])?.toString(),
              warning: response['warning']?.toString(),
            ),
          );
        }
      } catch (e) {
        // Restore only the failed comment if a refresh removed it.
        final currentCache = _commentsCache;

        if (currentCache != null &&
            !currentCache.any(
              (comment) => comment.id == commentId,
            )) {
          final insertionIndex = originalIndex > currentCache.length
              ? currentCache.length
              : originalIndex;

          currentCache.insert(insertionIndex, originalComment);
        }

        // Preserve the existing UI error notification.
        if (!emit.isDone) {
          emit(CommentsError(_resolveErrorMessage(e)));
        }
      } finally {
        _deletingCommentIds.remove(commentId);

        // Reject responses captured before completion of the mutation.
        _fetchRequestId++;

        if (!emit.isDone) {
          // Restore the visible list after success or failure.
          emit(CommentsLoaded(_visibleComments()));
        }
      }

      // BLoC owns refresh scheduling after a successful mutation.
      if (deleted && !isClosed) {
        add(const FetchComments());
      }
    });

    /// ==============================
    /// UPDATE
    /// ==============================
    on<UpdateComment>((event, emit) async {
      // Reject a duplicate mutation while its request is pending.
      final operationKey = event.commentId;

      if (!_updatingCommentIds.add(operationKey)) return;

      try {
        final response = await repository.updateComment(
          event.commentId,
          event.newBody,
        );

        emit(CommentActionSuccess(
          success: (response['message'] ?? response['success'])?.toString(),
          warning: response['warning']?.toString(),
        ));

        add(const FetchComments());
      } catch (e) {
        emit(CommentsError(_resolveErrorMessage(e)));
      } finally {
        // Always release the operation after success or failure.
        _updatingCommentIds.remove(operationKey);
      }
    });
  }
}
