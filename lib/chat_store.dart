import 'package:flutter/foundation.dart';

import 'chat_api.dart';
import 'chat_models.dart';

export 'chat_models.dart';

const liveRefreshInterval = Duration(seconds: 3);

class ChatStore extends ChangeNotifier {
  ChatStore({List<Conversation>? conversations, this.api})
    : _conversations = List<Conversation>.of(conversations ?? []) {
    for (final conversation in _conversations) {
      for (final message in conversation.messages) {
        if (message.id >= _nextLocalId) _nextLocalId = message.id + 1;
      }
      final latest = conversation.latest;
      if (latest != null && latest.id >= _nextLocalId) {
        _nextLocalId = latest.id + 1;
      }
    }
  }

  final ChatApi? api;

  final List<Conversation> _conversations;
  bool loading = false;
  String? error;
  int _nextLocalId = 1;

  List<Conversation> get conversations =>
      List<Conversation>.unmodifiable(_conversations);

  Conversation byId(int id) =>
      _conversations.firstWhere((conversation) => conversation.id == id);

  Future<void> refresh({bool silent = false}) async {
    final api = this.api;
    if (api == null) return;
    var changed = !silent;
    if (!silent) {
      loading = true;
      error = null;
      notifyListeners();
    }
    try {
      final items = await api.listConversations();
      if (silent && _sameInbox(items)) return;
      _adopt(items);
      if (silent) error = null;
      changed = true;
    } on ChatException catch (failure) {
      if (!silent || _conversations.isEmpty) error = failure.message;
      changed = true;
    } finally {
      if (!silent) loading = false;
      if (changed) notifyListeners();
    }
  }

  bool _sameInbox(List<Conversation> items) {
    if (items.length != _conversations.length) return false;
    for (var index = 0; index < items.length; index++) {
      final current = _conversations[index];
      final incoming = items[index];
      if (current.id != incoming.id || current.unread != incoming.unread) {
        return false;
      }
      if (current.latest?.id != incoming.latest?.id) return false;
      if (current.latest?.text != incoming.latest?.text) return false;
    }
    return true;
  }

  void _adopt(List<Conversation> items) {
    final previous = {for (final item in _conversations) item.id: item};
    _conversations
      ..clear()
      ..addAll(
        items.map((item) {
          final existing = previous[item.id];
          if (existing == null) return item;
          existing.unread = item.unread;
          final latest = item.latest;
          if (latest != null) existing.merge([latest]);
          return existing;
        }),
      );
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

  Future<void> syncThread(int id) async {
    final api = this.api;
    if (api == null) return;
    final index = _conversations.indexWhere((item) => item.id == id);
    if (index < 0) return;
    try {
      final page = await api.latestMessages(id);
      final conversation = _conversations[index];
      if (!conversation.merge(page)) return;
      if (page.any((message) => !message.isMine)) {
        try {
          final updated = await api.markRead(id);
          conversation.unread = updated.unread;
        } on ChatException {
          conversation.unread = 0;
        }
      }
      _promote(conversation);
      notifyListeners();
    } on ChatException {
      // The thread already on screen stays in place.
    }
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

  Future<void> sendFile(
    int id, {
    required List<int> bytes,
    required String filename,
    required String contentType,
    String text = '',
  }) async {
    final api = this.api;
    if (api == null) {
      throw const ChatException('Sign in to send a file.');
    }
    final conversation = byId(id);
    final message = await api.sendFile(
      id,
      bytes: bytes,
      filename: filename,
      contentType: contentType,
      text: text,
    );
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
