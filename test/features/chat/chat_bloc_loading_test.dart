import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:findway_mobile/features/chat/data/models/message_model.dart';
import 'package:findway_mobile/features/chat/data/repositories/chat_repository.dart';
import 'package:findway_mobile/features/chat/presentation/bloc/chat_bloc.dart';
import 'package:findway_mobile/features/chat/presentation/bloc/chat_event.dart';
import 'package:findway_mobile/features/chat/presentation/bloc/chat_state.dart';

// =============================================================================
// ISOLATED CHAT REPOSITORY
// =============================================================================

MessageModel message(int id) {
  return MessageModel(
    id: id,
    body: 'Message $id',
    senderId: 42,
    createdAt: DateTime.utc(2026, 12, 21, 10),
  );
}

class FakeChatRepository extends Fake implements ChatRepository {
  int conversationCalls = 0;
  int inboxCalls = 0;
  int translationCalls = 0;

  int? lastRecipientId;
  String? lastLocale;
  String? lastTranslationLocale;

  Object? conversationFailure;
  Object? inboxFailure;

  final conversations = <int, List<MessageModel>>{
    11: [message(101)],
    22: [message(202)],
  };

  List<dynamic> inbox = [
    {'recipient_id': 11, 'username': 'First user'},
    {'recipient_id': 22, 'username': 'Second user'},
  ];

  final translations = <String, Map<String, dynamic>>{
    'pl': {
      'chat.title': 'Wiadomości',
      'locale_code': 'pl',
    },
    'en': {
      'chat.title': 'Messages',
      'locale_code': 'en',
    },
  };

  final pendingConversations = <int, Completer<List<MessageModel>>>{};

  Completer<List<dynamic>>? pendingInbox;

  @override
  Future<List<MessageModel>> getConversation(
    int recipientId,
    String locale,
  ) async {
    conversationCalls++;

    lastRecipientId = recipientId;
    lastLocale = locale;

    final failure = conversationFailure;

    if (failure != null) {
      throw failure;
    }

    final pending = pendingConversations[recipientId];

    if (pending != null) {
      return pending.future;
    }

    return conversations[recipientId] ?? [];
  }

  @override
  Future<List<dynamic>> getInbox(String locale) async {
    inboxCalls++;
    lastLocale = locale;

    final failure = inboxFailure;

    if (failure != null) {
      throw failure;
    }

    if (pendingInbox != null) {
      return pendingInbox!.future;
    }

    return inbox;
  }

  @override
  Future<Map<String, dynamic>> getTranslations(
    String locale,
  ) async {
    translationCalls++;
    lastTranslationLocale = locale;

    return translations[locale] ?? {};
  }
}

// =============================================================================
// CHAT BLOC LOADING REGRESSION TESTS
// =============================================================================

void main() {
  late FakeChatRepository repository;
  late ChatBloc bloc;

  const timeout = Duration(seconds: 3);

  setUp(() {
    repository = FakeChatRepository();

    bloc = ChatBloc(
      repository: repository,
    );
  });

  tearDown(() async {
    for (final pending in repository.pendingConversations.values) {
      if (!pending.isCompleted) {
        pending.complete([]);
      }
    }

    final inbox = repository.pendingInbox;

    if (inbox != null && !inbox.isCompleted) {
      inbox.complete([]);
    }

    await bloc.close();
  });

  Future<void> flush() async {
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  }

  Future<ChatState> loadConversation({
    int recipientId = 11,
    String locale = 'pl',
  }) {
    final completed = bloc.stream
        .firstWhere(
          (state) => state is ChatLoaded || state is ChatError,
        )
        .timeout(timeout);

    bloc.add(
      FetchMessages(
        recipientId: recipientId,
        locale: locale,
      ),
    );

    return completed;
  }

  Future<ChatState> loadInbox({
    String locale = 'pl',
  }) {
    final completed = bloc.stream
        .firstWhere(
          (state) => state is InboxLoaded || state is ChatError,
        )
        .timeout(timeout);

    bloc.add(
      FetchInbox(locale: locale),
    );

    return completed;
  }

  // ==========================================================================
  // CONVERSATION LOADING
  // ==========================================================================

  group('ChatBloc — conversation loading', () {
    test('Initial state performs no request', () {
      expect(bloc.state, isA<ChatInitial>());
      expect(repository.conversationCalls, 0);
      expect(repository.inboxCalls, 0);
    });

    test('Loads messages and matching Rails translations', () async {
      final states = bloc.stream.take(2).toList().timeout(timeout);

      bloc.add(
        const FetchMessages(
          recipientId: 11,
          locale: 'pl',
        ),
      );

      final result = await states;

      expect(result[0], isA<ChatLoading>());
      expect(result[1], isA<ChatLoaded>());

      final loaded = result[1] as ChatLoaded;

      expect(loaded.messages.single.id, 101);
      expect(loaded.translations['chat.title'], 'Wiadomości');

      expect(repository.conversationCalls, 1);
      expect(repository.translationCalls, 1);
      expect(repository.lastRecipientId, 11);
      expect(repository.lastLocale, 'pl');
      expect(repository.lastTranslationLocale, 'pl');
    });

    test('Empty conversation is valid', () async {
      repository.conversations[11] = [];

      final state = await loadConversation() as ChatLoaded;

      expect(state.messages, isEmpty);
    });

    test('Conversation loading recovers after failure', () async {
      repository.conversationFailure = Exception('Temporary error');

      expect(await loadConversation(), isA<ChatError>());

      repository.conversationFailure = null;

      expect(await loadConversation(), isA<ChatLoaded>());
    });
  });

  // ==========================================================================
  // INBOX LOADING
  // ==========================================================================

  group('ChatBloc — inbox loading', () {
    test('Loads inbox and preserves request context', () async {
      final result = await loadInbox(
        locale: 'en',
      ) as InboxLoaded;

      expect(result.conversations, repository.inbox);
      expect(result.translations['chat.title'], 'Messages');

      expect(repository.inboxCalls, 1);
      expect(repository.translationCalls, 1);
      expect(repository.lastLocale, 'en');
    });

    test('Empty inbox is valid', () async {
      repository.inbox = [];

      final result = await loadInbox() as InboxLoaded;

      expect(result.conversations, isEmpty);
    });

    test('Inbox recovers after loading failure', () async {
      repository.inboxFailure = Exception('Temporary error');

      expect(await loadInbox(), isA<ChatError>());

      repository.inboxFailure = null;

      expect(await loadInbox(), isA<InboxLoaded>());
    });
  });

  // ==========================================================================
  // TRANSLATION CACHE INTEGRITY
  // ==========================================================================

  group('ChatBloc — translation isolation', () {
    test('Cached translations survive empty same-locale response', () async {
      await loadConversation(locale: 'pl');

      repository.translations['pl'] = {};

      final result = await loadConversation(
        locale: 'pl',
      ) as ChatLoaded;

      expect(
        result.translations['chat.title'],
        'Wiadomości',
      );
    });

    test('Inbox can reuse same-locale cached translations', () async {
      await loadConversation(locale: 'pl');

      repository.translations['pl'] = {};

      final result = await loadInbox(
        locale: 'pl',
      ) as InboxLoaded;

      expect(
        result.translations['chat.title'],
        'Wiadomości',
      );
    });

    test('Empty new locale cannot reuse previous language', () async {
      await loadConversation(locale: 'pl');

      repository.translations['en'] = {};

      final result = await loadConversation(
        locale: 'en',
      ) as ChatLoaded;

      expect(
        result.translations['chat.title'],
        isNot('Wiadomości'),
        reason: 'Previous language leaked into new locale',
      );
    });

    test('Loading new locale must not expose previous language', () async {
      await loadConversation(locale: 'pl');

      final loading = bloc.stream
          .firstWhere(
            (state) => state is ChatLoading,
          )
          .timeout(timeout);

      final completed = loadConversation(
        locale: 'en',
      );

      final state = await loading as ChatLoading;

      await completed;

      expect(
        state.translations['chat.title'],
        isNot('Wiadomości'),
      );
    });
  });

  // ==========================================================================
  // CONVERSATION RESPONSE CONCURRENCY
  // ==========================================================================

  group('ChatBloc — conversation isolation', () {
    test('Late first conversation cannot overwrite second', () async {
      final first = Completer<List<MessageModel>>();
      final second = Completer<List<MessageModel>>();

      repository.pendingConversations[11] = first;
      repository.pendingConversations[22] = second;

      bloc.add(
        const FetchMessages(
          recipientId: 11,
          locale: 'pl',
        ),
      );

      await flush();

      bloc.add(
        const FetchMessages(
          recipientId: 22,
          locale: 'en',
        ),
      );

      await flush();

      second.complete([message(202)]);
      await flush();

      first.complete([message(101)]);
      await flush();

      final state = bloc.state as ChatLoaded;

      expect(state.messages.single.id, 202);
      expect(state.translations['locale_code'], 'en');
    });

    test('Late conversation error cannot replace current chat', () async {
      final first = Completer<List<MessageModel>>();

      repository.pendingConversations[11] = first;

      bloc.add(
        const FetchMessages(
          recipientId: 11,
          locale: 'pl',
        ),
      );

      await flush();

      await loadConversation(
        recipientId: 22,
        locale: 'en',
      );

      first.completeError(
        Exception('Delayed conversation failure'),
      );

      await flush();

      expect(bloc.state, isA<ChatLoaded>());

      expect(
        (bloc.state as ChatLoaded).messages.single.id,
        202,
      );
    });

    test('Late conversation cannot overwrite newer inbox', () async {
      final pending = Completer<List<MessageModel>>();

      repository.pendingConversations[11] = pending;

      bloc.add(
        const FetchMessages(
          recipientId: 11,
          locale: 'pl',
        ),
      );

      await flush();

      await loadInbox(locale: 'en');

      pending.complete([message(101)]);
      await flush();

      expect(bloc.state, isA<InboxLoaded>());
    });

    test('Late inbox cannot overwrite newer conversation', () async {
      repository.pendingInbox = Completer<List<dynamic>>();

      bloc.add(
        const FetchInbox(locale: 'pl'),
      );

      await flush();

      await loadConversation(
        recipientId: 22,
        locale: 'en',
      );

      repository.pendingInbox!.complete(
        repository.inbox,
      );

      await flush();

      expect(bloc.state, isA<ChatLoaded>());

      expect(
        (bloc.state as ChatLoaded).messages.single.id,
        202,
      );
    });

    test('Stale response cannot contaminate translation cache', () async {
      final pending = Completer<List<MessageModel>>();

      repository.pendingConversations[11] = pending;

      bloc.add(
        const FetchMessages(
          recipientId: 11,
          locale: 'pl',
        ),
      );

      await flush();

      await loadConversation(
        recipientId: 22,
        locale: 'en',
      );

      pending.complete([message(101)]);
      await flush();

      repository.translations['en'] = {};

      final result = await loadConversation(
        recipientId: 22,
        locale: 'en',
      ) as ChatLoaded;

      expect(
        result.translations['chat.title'],
        'Messages',
        reason: 'Outdated response corrupted active translation cache',
      );
    });
  });
}
