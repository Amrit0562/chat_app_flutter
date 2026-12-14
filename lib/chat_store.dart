import 'package:flutter/foundation.dart';

import 'chat_api.dart';
import 'chat_models.dart';

export 'chat_models.dart';

class ChatStore extends ChangeNotifier {
  ChatStore({List<Conversation>? conversations, this.api})
    : _conversations = List<Conversation>.of(conversations ?? []);

  final ChatApi? api;

  final List<Conversation> _conversations;
  bool loading = false;
  String? error;
  int _nextLocalId = 1;

  List<Conversation> get conversations =>
      List<Conversation>.unmodifiable(_conversations);

  Conversation byId(int id) =>
      _conversations.firstWhere((conversation) => conversation.id == id);

  Future<void> refresh() async {
    final api = this.api;
    if (api == null) return;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final items = await api.listConversations();
      _conversations
        ..clear()
        ..addAll(items);
    } on ChatException catch (failure) {
      error = failure.message;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> loadMessages(int id) async {
    final api = this.api;
    final conversation = byId(id);
    if (api == null) {
      conversation.messagesReady = true;
      return;
    }
    try {
      conversation.setMessages(await api.messages(id));
      error = null;
    } on ChatException catch (failure) {
      error = failure.message;
    }
    notifyListeners();
  }

  Future<void> markRead(int id) async {
    final conversation = byId(id);
    final api = this.api;
    if (api == null) {
      if (conversation.unread == 0) return;
      conversation.unread = 0;
      notifyListeners();
      return;
    }
    if (conversation.unread == 0) return;
    try {
      final updated = await api.markRead(id);
      conversation.unread = updated.unread;
      error = null;
    } on ChatException catch (failure) {
      error = failure.message;
    }
    notifyListeners();
  }

  Future<void> send(int id, String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final conversation = byId(id);
    final api = this.api;
    if (api == null) {
      conversation.addMessage(
        Message(
          id: _nextLocalId++,
          text: trimmed,
          isMine: true,
          sentAt: DateTime.now(),
          senderName: 'You',
        ),
      );
      conversation.unread = 0;
      _promote(conversation);
      notifyListeners();
      return;
    }
    final message = await api.send(id, trimmed);
    conversation.addMessage(message);
    conversation.unread = 0;
    _promote(conversation);
    notifyListeners();
  }

  void _promote(Conversation conversation) {
    _conversations
      ..remove(conversation)
      ..insert(0, conversation);
  }
}
