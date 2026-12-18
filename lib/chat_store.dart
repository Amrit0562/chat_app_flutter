import 'package:flutter/foundation.dart';

import 'chat_api.dart';
import 'chat_models.dart';

export 'chat_models.dart';

const liveRefreshInterval = Duration(seconds: 2);

class ChatStore extends ChangeNotifier {
  ChatStore({
    List<Conversation>? conversations,
    this.api,
    this.canForward = false,
    List<ChatContact>? contacts,
  }) : _conversations = List<Conversation>.of(conversations ?? []),
       _localContacts = contacts {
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

  /// Sub admins can forward a message to other users, like the web panel.
  final bool canForward;

  final List<Conversation> _conversations;
  final List<ChatContact>? _localContacts;
  bool loading = false;
  String? error;
  int _nextLocalId = 1;

  /// Numbers each server read in the order it started, so a slow reply that
  /// left before a message was sent cannot make that message look deleted.
  int _requests = 0;

  /// The thread colors: null follows the device, otherwise dark or light.
  bool? darkThread;

  List<Conversation> get conversations =>
      List<Conversation>.unmodifiable(_conversations);

  Conversation byId(int id) =>
      _conversations.firstWhere((conversation) => conversation.id == id);

  void setDarkThread(bool dark) {
    darkThread = dark;
    notifyListeners();
  }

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
      final request = ++_requests;
      final items = await api.listConversations();
      if (silent && _sameInbox(items)) return;
      _adopt(items, request);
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
      if (current.latest?.signature != incoming.latest?.signature) {
        return false;
      }
    }
    return true;
  }

  void _adopt(List<Conversation> items, int request) {
    final previous = {for (final item in _conversations) item.id: item};
    _conversations
      ..clear()
      ..addAll(
        items.map((item) {
          final existing = previous[item.id];
          if (existing == null) return item;
          existing.unread = item.unread;
          existing.adoptLatest(item.latest, request: request);
          return existing;
        }),
      );
  }

  Future<void> loadMessages(int id) async {
    final api = this.api;
    final conversation = byId(id);
    if (api == null) {
      conversation.messagesReady = true;
      notifyListeners();
      return;
    }
    try {
      final request = ++_requests;
      conversation.setMessages(await api.messages(id), request: request);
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

  /// Pull the newest page and fold in new messages, edits, Seen receipts, and
  /// deletions made on another device or in the web panel.
  Future<void> syncThread(int id) async {
    final api = this.api;
    if (api == null) return;
    final index = _conversations.indexWhere((item) => item.id == id);
    if (index < 0) return;
    final conversation = _conversations[index];
    if (!conversation.messagesReady) return;
    try {
      final request = ++_requests;
      final page = await api.latestPage(id);
      final latestBefore = conversation.latest?.id ?? 0;
      if (!conversation.reconcile(page, request: request)) return;
      final arrived = page.messages.any(
        (message) => !message.isMine && message.id > latestBefore,
      );
      if (arrived) {
        try {
          final updated = await api.markRead(id);
          conversation.unread = updated.unread;
        } on ChatException {
          conversation.unread = 0;
        }
        _promote(conversation);
      }
      notifyListeners();
    } on ChatException {
      // The thread already on screen stays in place.
    }
  }

  Future<void> send(int id, String text, {Message? replyTo}) async {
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
          replyTo: replyTo == null ? null : _quote(replyTo),
        ),
      );
      conversation.unread = 0;
      _promote(conversation);
      notifyListeners();
      return;
    }
    final message = await api.send(id, trimmed, replyToId: replyTo?.id);
    conversation.addMessage(message);
    conversation.unread = 0;
    _promote(conversation);
    notifyListeners();
  }

  MessageReply _quote(Message message) => MessageReply(
    id: message.id,
    text: previewText(message),
    senderName: message.senderName,
    type: message.type,
  );

  Future<void> sendFile(
    int id, {
    required List<int> bytes,
    required String filename,
    required String contentType,
    String text = '',
    Message? replyTo,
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
      replyToId: replyTo?.id,
    );
    conversation.addMessage(message);
    conversation.unread = 0;
    _promote(conversation);
    notifyListeners();
  }

  Future<void> edit(int id, Message message, String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || trimmed == message.text) return;
    if (!message.isText) {
      throw const ChatException('Only a text message can be edited.');
    }
    final conversation = byId(id);
    final api = this.api;
    final updated = api == null
        ? message.copyWith(text: trimmed, editedAt: DateTime.now())
        : await api.edit(id, message.id, trimmed);
    conversation.replaceMessage(updated);
    notifyListeners();
  }

  Future<void> delete(int id, Message message) async {
    final api = this.api;
    if (api != null) await api.delete(id, message.id);
    byId(id).removeMessage(message.id);
    notifyListeners();
  }

  Future<List<ChatContact>> contacts() async {
    final api = this.api;
    if (api == null) return _localContacts ?? const [];
    return api.contacts();
  }

  Future<int> forward(Message message, List<ChatContact> people) async {
    final api = this.api;
    if (api == null) return people.length;
    final count = await api.forward(
      message.id,
      people.map((person) => person.userId).toList(),
    );
    await refresh(silent: true);
    return count;
  }

  void _promote(Conversation conversation) {
    _conversations
      ..remove(conversation)
      ..insert(0, conversation);
  }
}
