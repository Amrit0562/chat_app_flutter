import 'package:flutter/material.dart';

class Message {
  const Message({
    required this.text,
    required this.isMine,
    required this.sentAt,
    this.senderName,
  });

  final String text;
  final bool isMine;
  final DateTime sentAt;
  final String? senderName;
}

class Conversation {
  Conversation({
    required this.id,
    required this.title,
    required this.initials,
    required this.color,
    required this.subtitle,
    required List<Message> messages,
    this.unread = 0,
    this.isGroup = false,
  }) : _messages = List<Message>.of(messages);

  final String id;
  final String title;
  final String initials;
  final Color color;
  final String subtitle;
  final bool isGroup;

  final List<Message> _messages;
  int unread;

  List<Message> get messages => List<Message>.unmodifiable(_messages);

  Message get latest => _messages.last;

  void addMessage(Message message) => _messages.add(message);
}

class ChatStore extends ChangeNotifier {
  ChatStore.withSamples() : _conversations = _sampleConversations();

  final List<Conversation> _conversations;

  List<Conversation> get conversations =>
      List<Conversation>.unmodifiable(_conversations);

  Conversation byId(String id) =>
      _conversations.firstWhere((conversation) => conversation.id == id);

  void markRead(String id) {
    final conversation = byId(id);
    if (conversation.unread == 0) return;
    conversation.unread = 0;
    notifyListeners();
  }

  void send(String id, String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final conversation = byId(id);
    conversation.addMessage(
      Message(text: trimmed, isMine: true, sentAt: DateTime.now()),
    );
    conversation.unread = 0;
    _conversations
      ..remove(conversation)
      ..insert(0, conversation);
    notifyListeners();
  }
}

String messagePreview(Conversation conversation) {
  final latest = conversation.latest;
  if (latest.isMine) return 'You: ${latest.text}';
  final sender = latest.senderName;
  if (conversation.isGroup && sender != null) return '$sender: ${latest.text}';
  return latest.text;
}

String formatChatTime(DateTime time) {
  final now = DateTime.now();
  final isToday =
      time.year == now.year && time.month == now.month && time.day == now.day;
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final minute = time.minute.toString().padLeft(2, '0');
  final period = time.hour >= 12 ? 'PM' : 'AM';
  if (isToday) return '$hour:$minute $period';

  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[time.month - 1]} ${time.day}';
}

List<Conversation> _sampleConversations() {
  final now = DateTime.now();

  return [
    Conversation(
      id: 'maya',
      title: 'Maya Chen',
      initials: 'MC',
      color: const Color(0xFF0F766E),
      subtitle: 'Active now',
      unread: 1,
      messages: [
        Message(
          text: 'Hey, did you see the new layout?',
          isMine: false,
          sentAt: now.subtract(const Duration(minutes: 20)),
        ),
        Message(
          text: 'Yeah, the spacing feels much better.',
          isMine: true,
          sentAt: now.subtract(const Duration(minutes: 12)),
        ),
        Message(
          text: 'Are you free after 4?',
          isMine: false,
          sentAt: now.subtract(const Duration(minutes: 2)),
        ),
      ],
    ),
    Conversation(
      id: 'design',
      title: 'Design crew',
      initials: 'DC',
      color: const Color(0xFF1D4ED8),
      subtitle: 'Maya, Jordan, Priya',
      unread: 2,
      isGroup: true,
      messages: [
        Message(
          text: 'Can we simplify the composer?',
          isMine: false,
          senderName: 'Maya',
          sentAt: now.subtract(const Duration(minutes: 50)),
        ),
        Message(
          text: 'The send button should stay visible.',
          isMine: false,
          senderName: 'Jordan',
          sentAt: now.subtract(const Duration(minutes: 40)),
        ),
        Message(
          text: "Let's review the palette tomorrow.",
          isMine: false,
          senderName: 'Priya',
          sentAt: now.subtract(const Duration(minutes: 25)),
        ),
      ],
    ),
    Conversation(
      id: 'jordan',
      title: 'Jordan Ellis',
      initials: 'JE',
      color: const Color(0xFFB45309),
      subtitle: 'Active now',
      messages: [
        Message(
          text: 'I pushed the icon set.',
          isMine: false,
          sentAt: now.subtract(const Duration(hours: 3)),
        ),
        Message(
          text: 'Sent the mockups to the thread.',
          isMine: true,
          sentAt: now.subtract(const Duration(hours: 2)),
        ),
      ],
    ),
    Conversation(
      id: 'sam',
      title: 'Sam Okonkwo',
      initials: 'SO',
      color: const Color(0xFF7C3AED),
      subtitle: 'Last seen recently',
      messages: [
        Message(
          text: 'The crash on send is gone.',
          isMine: false,
          sentAt: now.subtract(const Duration(days: 1, hours: 2)),
        ),
        Message(
          text: 'Thanks, that fixed it.',
          isMine: true,
          sentAt: now.subtract(const Duration(days: 1, hours: 1)),
        ),
      ],
    ),
    Conversation(
      id: 'riley',
      title: 'Riley Park',
      initials: 'RP',
      color: const Color(0xFFBE123C),
      subtitle: 'Active now',
      messages: [
        Message(
          text: 'Are we still on for coffee?',
          isMine: false,
          sentAt: now.subtract(const Duration(days: 3, hours: 4)),
        ),
        Message(
          text: 'See you tomorrow.',
          isMine: true,
          sentAt: now.subtract(const Duration(days: 3, hours: 3)),
        ),
      ],
    ),
  ];
}
