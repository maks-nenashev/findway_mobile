import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/chat/data/models/message_model.dart';
import 'package:findway_mobile/features/chat/data/repositories/chat_repository.dart';
import 'package:findway_mobile/features/chat/presentation/bloc/chat_bloc.dart';
import 'package:findway_mobile/features/chat/presentation/bloc/chat_event.dart';
import 'package:findway_mobile/features/chat/presentation/bloc/chat_state.dart';

// ============================================================
// FINDWAY — CHAT MESSAGE REGRESSION TESTS
// ============================================================

MessageModel makeMessage(int id, String body) {
  return MessageModel(
    id: id,
    body: body,
    senderId: 99,
    createdAt: DateTime.utc(2026, 12, 21, 10).add(Duration(seconds: id)),
    isRead: false,
  );
}

// ============================================================
// CONTROLLED SEND REQUEST
// ============================================================

class PendingSend {
  final int recipientId;
  final String body;
  final String locale;

  final completer = Completer<MessageModel>();

  PendingSend(this.recipientId, this.body, this.locale);

  void succeed(int id) {
    completer.complete(makeMessage(id, body));
  }

  void fail() {
    completer.completeError(
      Exception('Message transmission failed'),
    );
  }
}

// ============================================================
// FAKE REPOSITORY
// ============================================================

class FakeChatRepository extends Fake implements ChatRepository {
  final List<PendingSend> sends = [];

  @override
  Future<List<MessageModel>> getConversation(
    int recipientId,
    String locale,
  ) async {
    return [
      makeMessage(recipientId * 100, 'Existing message'),
    ];
  }

  @override
  Future<Map<String, dynamic>> getTranslations(
    String locale,
  ) async {
    return {
      'chat.title': locale == 'pl' ? 'Wiadomości' : 'Messages',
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
  Future<MessageModel> sendMessage(
    int recipientId,
    String body,
    String locale,
  ) {
    final request = PendingSend(
      recipientId,
      body,
      locale,
    );

    sends.add(request);

    return request.completer.future;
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
    String locale = 'pl',
  }) async {
    final completed =
        bloc.stream.firstWhere((state) => state is ChatLoaded).timeout(timeout);

    bloc.add(FetchMessages(
      recipientId: recipientId,
      locale: locale,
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

  Future<void> send(
    String body, {
    int recipientId = 11,
    String locale = 'pl',
  }) async {
    bloc.add(SendMessage(
      recipientId: recipientId,
      body: body,
      locale: locale,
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
    // Release every pending request even after a failed test.
    for (final request in repository.sends) {
      if (!request.completer.isCompleted) {
        request.succeed(9999);
      }
    }

    await flush();
    await bloc.close();
  });

  // ==========================================================
  // SUCCESSFUL TRANSMISSION
  // ==========================================================

  group('ChatBloc — message transmission', () {
    test('Successful send appends message', () async {
      await openChat();

      await send('Hello FindWay');

      expect(repository.sends, hasLength(1));

      repository.sends.single.succeed(1101);

      await flush();

      expect(currentIds(), [1100, 1101]);
    });

    test('All message parameters reach repository', () async {
      await openChat(
        recipientId: 22,
        locale: 'uk',
      );

      await send(
        'Привіт FindWay',
        recipientId: 22,
        locale: 'uk',
      );

      final request = repository.sends.single;

      expect(request.recipientId, 22);
      expect(request.body, 'Привіт FindWay');
      expect(request.locale, 'uk');

      request.succeed(2201);

      await flush();

      expect(currentIds(), [2200, 2201]);
    });

    test('Sending preserves translations', () async {
      await openChat();

      final previous = bloc.state as ChatLoaded;

      await send('New message');

      repository.sends.single.succeed(1101);

      await flush();

      final current = bloc.state as ChatLoaded;

      expect(
        current.translations,
        previous.translations,
      );

      expect(currentIds(), [1100, 1101]);
    });

    test('Sending does not mutate previous state', () async {
      await openChat();

      final previous = bloc.state as ChatLoaded;

      await send('New message');

      repository.sends.single.succeed(1101);

      await flush();

      expect(previous.messages, hasLength(1));
      expect(previous.messages.single.id, 1100);
      expect(currentIds(), [1100, 1101]);
    });

    test('Sending without loaded conversation is ignored', () async {
      await send('Invalid context');

      expect(repository.sends, isEmpty);
      expect(bloc.state, isA<ChatInitial>());
    });
  });

  // ==========================================================
  // FAILURE AND RECOVERY
  // ==========================================================

  group('ChatBloc — message errors', () {
    test('Failed transmission emits ChatError', () async {
      await openChat();

      await send('Failed message');

      repository.sends.single.fail();

      await flush();

      expect(bloc.state, isA<ChatError>());

      expect(
        (bloc.state as ChatError).message,
        contains('Message transmission failed'),
      );
    });

    test('Transmission recovers after conversation reload', () async {
      await openChat();

      await send('First attempt');

      repository.sends.single.fail();

      await flush();

      expect(bloc.state, isA<ChatError>());

      await openChat();

      await send('Second attempt');

      repository.sends.last.succeed(1102);

      await flush();

      expect(repository.sends, hasLength(2));
      expect(currentIds(), [1100, 1102]);
    });
  });

  // ==========================================================
  // CONCURRENT TRANSMISSION
  // ==========================================================

  group('ChatBloc — send concurrency', () {
    test('Two concurrent messages must both be preserved', () async {
      await openChat();

      await send('First message');
      await send('Second message');

      expect(repository.sends, hasLength(2));

      repository.sends[0].succeed(1101);

      await flush();

      repository.sends[1].succeed(1102);

      await flush();

      expect(currentIds(), [1100, 1101, 1102]);
    });

    test('Reverse completion order cannot lose messages', () async {
      await openChat();

      await send('First message');
      await send('Second message');

      expect(repository.sends, hasLength(2));

      repository.sends[1].succeed(1102);

      await flush();

      repository.sends[0].succeed(1101);

      await flush();

      expect(
        currentIds(),
        unorderedEquals([1100, 1101, 1102]),
      );
    });

    test('Identical pending submission is not duplicated', () async {
      await openChat();

      await send('Repeated message');
      await send('Repeated message');

      expect(
        repository.sends,
        hasLength(1),
        reason: 'Identical pending request was duplicated',
      );

      repository.sends.single.succeed(1101);

      await flush();

      expect(currentIds(), [1100, 1101]);

      // Sending the same content again after completion
      // remains a legitimate user action.
      await send('Repeated message');

      expect(repository.sends, hasLength(2));

      repository.sends.last.succeed(1102);

      await flush();

      expect(currentIds(), [1100, 1101, 1102]);
    });
  });

  // ==========================================================
  // CONVERSATION ISOLATION
  // ==========================================================

  group('ChatBloc — send isolation', () {
    test('Late send cannot replace another conversation', () async {
      await openChat(recipientId: 11);

      await send('Message to first user');

      await openChat(recipientId: 22);

      expect(currentIds(), [2200]);

      repository.sends.single.succeed(1101);

      await flush();

      expect(
        currentIds(),
        [2200],
        reason: 'Previous conversation replaced active chat',
      );
    });

    test('Late send error cannot replace active inbox', () async {
      await openChat();

      await send('Pending message');

      await openInbox();

      repository.sends.single.fail();

      await flush();

      expect(
        bloc.state,
        isA<InboxLoaded>(),
        reason: 'Outdated send failure replaced inbox',
      );
    });
  });
}
