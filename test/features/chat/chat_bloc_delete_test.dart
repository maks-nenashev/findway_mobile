import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/chat/data/models/message_model.dart';
import 'package:findway_mobile/features/chat/data/repositories/chat_repository.dart';
import 'package:findway_mobile/features/chat/presentation/bloc/chat_bloc.dart';
import 'package:findway_mobile/features/chat/presentation/bloc/chat_event.dart';
import 'package:findway_mobile/features/chat/presentation/bloc/chat_state.dart';

// ============================================================
// FINDWAY — CHAT DELETION REGRESSION TESTS
// ============================================================

MessageModel makeMessage(int id) {
  return MessageModel(
    id: id,
    body: 'Message $id',
    senderId: 99,
    createdAt: DateTime.utc(2026, 12, 21, 10).add(Duration(seconds: id)),
    isRead: false,
  );
}

// ============================================================
// CONTROLLED REPOSITORY
// ============================================================

class FakeChatRepository extends Fake implements ChatRepository {
  final List<int> deletedRecipients = [];

  final List<Completer<void>> deletions = [];

  final List<Completer<MessageModel>> sends = [];

  final List<Completer<List<MessageModel>>> pendingFetches = [];

  bool delayNextFetch = false;

  @override
  Future<List<MessageModel>> getConversation(
    int recipientId,
    String locale,
  ) async {
    if (delayNextFetch) {
      delayNextFetch = false;

      final completer = Completer<List<MessageModel>>();

      pendingFetches.add(completer);

      return completer.future;
    }

    return [makeMessage(recipientId * 100)];
  }

  @override
  Future<Map<String, dynamic>> getTranslations(
    String locale,
  ) async {
    return {
      'chat.title': 'Wiadomości',
      'locale_code': locale,
    };
  }

  @override
  Future<List<dynamic>> getInbox(String locale) async {
    return [
      {'recipient_id': 11},
      {'recipient_id': 22},
    ];
  }

  @override
  Future<void> deleteConversation(int recipientId) {
    deletedRecipients.add(recipientId);

    final completer = Completer<void>();

    deletions.add(completer);

    return completer.future;
  }

  @override
  Future<MessageModel> sendMessage(
    int recipientId,
    String body,
    String locale,
  ) {
    final completer = Completer<MessageModel>();

    sends.add(completer);

    return completer.future;
  }
}

// ============================================================
// TEST SUITE
// ============================================================

void main() {
  late FakeChatRepository repository;
  late ChatBloc bloc;

  const timeout = Duration(seconds: 3);

  Future<void> flush() async {
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }

  Future<void> openChat({
    int recipientId = 11,
  }) async {
    final completed =
        bloc.stream.firstWhere((state) => state is ChatLoaded).timeout(timeout);

    bloc.add(FetchMessages(
      recipientId: recipientId,
      locale: 'pl',
    ));

    await completed;
  }

  Future<void> openInbox() async {
    final completed = bloc.stream
        .firstWhere((state) => state is InboxLoaded)
        .timeout(timeout);

    bloc.add(const FetchInbox(locale: 'pl'));

    await completed;
  }

  Future<void> deleteChat({
    int recipientId = 11,
  }) async {
    bloc.add(DeleteChat(
      recipientId: recipientId,
    ));

    await flush();
  }

  Future<void> sendMessage() async {
    bloc.add(const SendMessage(
      recipientId: 11,
      body: 'Pending message',
      locale: 'pl',
    ));

    await flush();
  }

  List<int> currentIds() {
    expect(bloc.state, isA<ChatLoaded>());

    return (bloc.state as ChatLoaded)
        .messages
        .map((message) => message.id)
        .toList();
  }

  setUp(() {
    repository = FakeChatRepository();
    bloc = ChatBloc(repository: repository);
  });

  tearDown(() async {
    for (final request in repository.deletions) {
      if (!request.isCompleted) {
        request.complete();
      }
    }

    for (final request in repository.sends) {
      if (!request.isCompleted) {
        request.complete(makeMessage(9999));
      }
    }

    for (final request in repository.pendingFetches) {
      if (!request.isCompleted) {
        request.complete([]);
      }
    }

    await flush();
    await bloc.close();
  });

  // ==========================================================
  // SUCCESSFUL DELETION
  // ==========================================================

  group('ChatBloc — conversation deletion', () {
    test('Successful deletion clears messages', () async {
      await openChat();

      expect(currentIds(), [1100]);

      await deleteChat();

      repository.deletions.single.complete();

      await flush();

      expect(currentIds(), isEmpty);
    });

    test('Correct recipient reaches repository', () async {
      await openChat(recipientId: 22);

      await deleteChat(recipientId: 22);

      expect(repository.deletedRecipients, [22]);

      repository.deletions.single.complete();

      await flush();

      expect(currentIds(), isEmpty);
    });

    test('Deletion preserves active translations', () async {
      await openChat();

      final previous = bloc.state as ChatLoaded;

      await deleteChat();

      repository.deletions.single.complete();

      await flush();

      final current = bloc.state as ChatLoaded;

      expect(current.translations, previous.translations);
      expect(current.messages, isEmpty);
    });

    test('Deletion does not mutate previous state', () async {
      await openChat();

      final previous = bloc.state as ChatLoaded;

      await deleteChat();

      repository.deletions.single.complete();

      await flush();

      expect(previous.messages, hasLength(1));
      expect(previous.messages.single.id, 1100);
      expect(currentIds(), isEmpty);
    });
  });

  // ==========================================================
  // FAILURE AND RECOVERY
  // ==========================================================

  group('ChatBloc — deletion errors', () {
    test('Failed deletion emits ChatError', () async {
      await openChat();

      await deleteChat();

      repository.deletions.single.completeError(
        Exception('Deletion rejected'),
      );

      await flush();

      expect(bloc.state, isA<ChatError>());

      expect(
        (bloc.state as ChatError).message,
        contains('Deletion rejected'),
      );
    });

    test('Deletion can retry after failure', () async {
      await openChat();

      await deleteChat();

      repository.deletions.single.completeError(
        Exception('Temporary failure'),
      );

      await flush();

      await openChat();

      await deleteChat();

      expect(repository.deletions, hasLength(2));

      repository.deletions.last.complete();

      await flush();

      expect(currentIds(), isEmpty);
    });
  });

  // ==========================================================
  // CONCURRENT DELETION
  // ==========================================================

  group('ChatBloc — deletion concurrency', () {
    test('Pending deletion cannot execute twice', () async {
      await openChat();

      await deleteChat();
      await deleteChat();

      expect(
        repository.deletions,
        hasLength(1),
        reason: 'Duplicate deletion request',
      );

      repository.deletions.single.complete();

      await flush();

      expect(currentIds(), isEmpty);
    });

    test('Late deletion cannot clear another conversation', () async {
      await openChat(recipientId: 11);

      await deleteChat();

      await openChat(recipientId: 22);

      expect(currentIds(), [2200]);

      repository.deletions.single.complete();

      await flush();

      expect(
        currentIds(),
        [2200],
        reason: 'Deletion modified another conversation',
      );
    });

    test('Late deletion failure cannot replace active inbox', () async {
      await openChat();

      await deleteChat();

      await openInbox();

      repository.deletions.single.completeError(
        Exception('Delayed deletion failure'),
      );

      await flush();

      expect(bloc.state, isA<InboxLoaded>());
    });
  });

  // ==========================================================
  // CROSS-OPERATION INTEGRITY
  // ==========================================================

  group('ChatBloc — deletion integrity', () {
    test('Late send cannot restore deleted conversation', () async {
      await openChat();

      await sendMessage();

      expect(repository.sends, hasLength(1));

      await deleteChat();

      repository.deletions.single.complete();

      await flush();

      expect(currentIds(), isEmpty);

      repository.sends.single.complete(
        makeMessage(1101),
      );

      await flush();

      expect(
        currentIds(),
        isEmpty,
        reason: 'Late send restored deleted messages',
      );
    });

    test('Late send error cannot replace deleted conversation', () async {
      await openChat();

      await sendMessage();

      await deleteChat();

      repository.deletions.single.complete();

      await flush();

      repository.sends.single.completeError(
        Exception('Delayed send failure'),
      );

      await flush();

      expect(currentIds(), isEmpty);
    });

    test('Late fetch cannot restore deleted conversation', () async {
      await openChat();

      repository.delayNextFetch = true;

      bloc.add(const FetchMessages(
        recipientId: 11,
        locale: 'pl',
      ));

      await flush();

      expect(repository.pendingFetches, hasLength(1));

      await deleteChat();

      expect(repository.deletions, hasLength(1));

      repository.deletions.single.complete();

      await flush();

      expect(currentIds(), isEmpty);

      repository.pendingFetches.single.complete([
        makeMessage(1100),
        makeMessage(1101),
      ]);

      await flush();

      expect(
        currentIds(),
        isEmpty,
        reason: 'Late GET restored deleted messages',
      );
    });

    test('Sending is blocked during pending deletion', () async {
      await openChat();

      await deleteChat();

      await sendMessage();

      expect(
        repository.sends,
        isEmpty,
        reason: 'Message sent during destructive operation',
      );

      repository.deletions.single.complete();

      await flush();

      expect(currentIds(), isEmpty);
    });
  });
}
