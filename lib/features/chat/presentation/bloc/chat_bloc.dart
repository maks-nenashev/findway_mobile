import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/models/message_model.dart';
import '../../data/repositories/chat_repository.dart';
import 'chat_event.dart';
import 'chat_state.dart';

class ChatBloc extends Bloc<ChatEvent, ChatState> {
  final ChatRepository repository;

  // ==========================================================
  // REQUEST GENERATION AND LOCALE ISOLATION
  // ==========================================================

  int _viewRequestId = 0;

  int? _activeRecipientId;

  ChatLoaded? _lastLoadedConversation;

  // Identical requests are blocked only while pending.

  final Set<(int, String, String)> _pendingSends = {};

  // One destructive operation per conversation.
  final Map<int, Completer<void>> _pendingDeletions = {};

  final Map<String, Map<String, dynamic>> _translationsByLocale = {};

  Map<String, dynamic> _translationsCache = <String, dynamic>{};

  Map<String, dynamic> _translationsForLocale(String locale) {
    return _translationsByLocale[locale] ?? const <String, dynamic>{};
  }

  void _storeTranslations(
    String locale,
    Map<String, dynamic> incoming,
  ) {
    if (incoming.isNotEmpty) {
      _translationsByLocale[locale] = Map<String, dynamic>.from(incoming);
    }

    _translationsCache = _translationsForLocale(locale);
  }

  ChatBloc({required this.repository}) : super(ChatInitial()) {
    on<FetchMessages>(_onFetchMessages);
    on<SendMessage>(_onSendMessage);
    on<DeleteChat>(_onDeleteChat);
    on<FetchInbox>(_onFetchInbox);
  }

  // ==========================================================
  // CONVERSATION LOADING
  // ==========================================================

  Future<void> _onFetchMessages(
    FetchMessages event,
    Emitter<ChatState> emit,
  ) async {
    final requestId = ++_viewRequestId;

    _activeRecipientId = event.recipientId;
    _lastLoadedConversation = null;

    _translationsCache = _translationsForLocale(event.locale);

    emit(ChatLoading(translations: _translationsCache));

    try {
      // Do not fetch a conversation while its deletion
      // is still being processed by Rails.
      final pendingDeletion = _pendingDeletions[event.recipientId];

      if (pendingDeletion != null) {
        await pendingDeletion.future;
      }

      if (requestId != _viewRequestId || emit.isDone) {
        return;
      }

      final responses = await Future.wait<dynamic>([
        repository.getConversation(
          event.recipientId,
          event.locale,
        ),
        repository.getTranslations(event.locale),
      ]);

      // A stale request must not modify state or translations.
      if (requestId != _viewRequestId || emit.isDone) return;

      final messages = responses[0] as List<MessageModel>;

      final incomingTranslations = responses[1] as Map<String, dynamic>;

      _storeTranslations(event.locale, incomingTranslations);

      final loaded = ChatLoaded(
        messages: messages,
        translations: _translationsCache,
      );

      _lastLoadedConversation = loaded;

      emit(loaded);
    } catch (e) {
      if (requestId != _viewRequestId || emit.isDone) return;

      emit(ChatError(e.toString()));
    }
  }

  // ==========================================================
  // MESSAGE TRANSMISSION
  // ==========================================================

  Future<void> _onSendMessage(
    SendMessage event,
    Emitter<ChatState> emit,
  ) async {
    if (state is! ChatLoaded) return;

    if (_activeRecipientId != event.recipientId) return;

    if (_pendingDeletions.containsKey(event.recipientId)) {
      return;
    }

    final requestId = _viewRequestId;

    final requestKey = (
      event.recipientId,
      event.body,
      event.locale,
    );

    // Block identical unfinished submissions.
    if (!_pendingSends.add(requestKey)) return;

    try {
      final newMessage = await repository.sendMessage(
        event.recipientId,
        event.body,
        event.locale,
      );

      // Never allow an older conversation to replace
      // the currently displayed conversation or inbox.
      if (requestId != _viewRequestId ||
          _activeRecipientId != event.recipientId ||
          emit.isDone) {
        return;
      }

      // Read the latest state AFTER the network operation.
      final currentState = state;

      final current =
          currentState is ChatLoaded ? currentState : _lastLoadedConversation;

      if (current == null) return;

      final updated = List<MessageModel>.from(
        current.messages,
      );

      // Deduplicate by authoritative Rails message ID.
      final existingIndex = updated.indexWhere(
        (message) => message.id == newMessage.id,
      );

      if (existingIndex == -1) {
        updated.add(newMessage);
      } else {
        updated[existingIndex] = newMessage;
      }

      // Preserve chronological ordering independently
      // of HTTP response completion order.
      updated.sort((first, second) {
        final result = first.createdAt.compareTo(
          second.createdAt,
        );

        return result != 0 ? result : first.id.compareTo(second.id);
      });

      final loaded = ChatLoaded(
        messages: updated,
        translations: current.translations,
      );

      _lastLoadedConversation = loaded;

      emit(loaded);
    } catch (e) {
      if (requestId != _viewRequestId ||
          _activeRecipientId != event.recipientId ||
          emit.isDone) {
        return;
      }

      emit(ChatError(e.toString()));
    } finally {
      // Always release the pending-request lock.
      _pendingSends.remove(requestKey);
    }
  }

  // ==========================================================
  // CONVERSATION DELETION
  // ==========================================================

  Future<void> _onDeleteChat(
    DeleteChat event,
    Emitter<ChatState> emit,
  ) async {
    final recipientId = event.recipientId;

    // A destructive operation must target the active chat.
    if (_activeRecipientId != recipientId) return;

    // Prevent duplicate deletion requests.
    if (_pendingDeletions.containsKey(recipientId)) {
      return;
    }

    final completion = Completer<void>();

    _pendingDeletions[recipientId] = completion;

    // Invalidate all previous reads and sends.
    final requestId = ++_viewRequestId;

    try {
      await repository.deleteConversation(recipientId);

      // The user may already be viewing another chat
      // or the inbox.
      if (requestId != _viewRequestId ||
          _activeRecipientId != recipientId ||
          emit.isDone) {
        return;
      }

      final loaded = ChatLoaded(
        messages: const <MessageModel>[],
        translations: _translationsCache,
      );

      // Clear the last accepted conversation snapshot too.
      _lastLoadedConversation = loaded;

      emit(loaded);
    } catch (e) {
      // Ignore errors belonging to a superseded view.
      if (requestId != _viewRequestId ||
          _activeRecipientId != recipientId ||
          emit.isDone) {
        return;
      }

      emit(ChatError(e.toString()));
    } finally {
      // Release waiting operations after success or failure.
      _pendingDeletions.remove(recipientId);

      completion.complete();
    }
  }

  Future<void> _onFetchInbox(
    FetchInbox event,
    Emitter<ChatState> emit,
  ) async {
    final requestId = ++_viewRequestId;

    _activeRecipientId = null;
    _lastLoadedConversation = null;

    _translationsCache = _translationsForLocale(event.locale);

    emit(ChatLoading(translations: _translationsCache));

    try {
      final responses = await Future.wait<dynamic>([
        repository.getInbox(event.locale),
        repository.getTranslations(event.locale),
      ]);

      // Inbox and conversations share one request generation.
      if (requestId != _viewRequestId || emit.isDone) return;

      final conversations = responses[0] as List<dynamic>;

      final incomingTranslations = responses[1] as Map<String, dynamic>;

      _storeTranslations(event.locale, incomingTranslations);

      emit(InboxLoaded(
        conversations,
        translations: _translationsCache,
      ));
    } catch (e) {
      if (requestId != _viewRequestId || emit.isDone) return;

      emit(ChatError(e.toString()));
    }
  }
}
