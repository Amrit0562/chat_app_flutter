import 'package:flutter/material.dart';

class Message {
  const Message({
    required this.id,
    required this.text,
    required this.isMine,
    required this.sentAt,
    required this.senderName,
  });

  final int id;
  final String text;
  final bool isMine;
  final DateTime sentAt;
  final String senderName;

  factory Message.fromJson(Map<String, dynamic> json) {
    return Message(
      id: json['id'] as int,
      text: json['text'] as String,
      isMine: json['is_mine'] == true,
      sentAt: DateTime.parse(json['sent_at'] as String).toLocal(),
      senderName: json['sender_name'] as String? ?? '',
    );
  }
}

class Conversation {
  Conversation({
    required this.id,
    required this.title,
    required this.initials,
    required this.color,
    required this.subtitle,
    List<Message> messages = const [],
    this.unread = 0,
    Message? latest,
    bool? messagesReady,
  }) : _messages = List<Message>.of(messages),
       messagesReady = messagesReady ?? messages.isNotEmpty {
    _latest = latest;
  }

  final int id;
  final String title;
  final String initials;
  final Color color;
  final String subtitle;

  final List<Message> _messages;
  Message? _latest;
  int unread;
  bool messagesReady;

  List<Message> get messages => List<Message>.unmodifiable(_messages);

  Message? get latest => _latest ?? (_messages.isEmpty ? null : _messages.last);

  bool addMessage(Message message) {
    if (_messages.any((item) => item.id == message.id)) {
      _latest = _messages.last;
      return false;
    }
    _messages.add(message);
    _latest = message;
    messagesReady = true;
    return true;
  }

  bool merge(List<Message> incoming) {
    var added = false;
    for (final message in incoming) {
      if (addMessage(message)) added = true;
    }
    if (!added) return false;
    _messages.sort((a, b) => a.id.compareTo(b.id));
    _latest = _messages.last;
    return true;
  }

  void setMessages(List<Message> messages) {
    _messages
      ..clear()
      ..addAll(messages);
    if (messages.isNotEmpty) _latest = messages.last;
    messagesReady = true;
  }

  factory Conversation.fromJson(Map<String, dynamic> json) {
    final latest = json['latest'];
    return Conversation(
      id: json['id'] as int,
      title: json['title'] as String,
      initials: json['initials'] as String,
      color: colorFromHex(json['color'] as String),
      subtitle: json['subtitle'] as String,
      unread: json['unread'] as int? ?? 0,
      latest: latest is Map<String, dynamic> ? Message.fromJson(latest) : null,
    );
  }
}

Color colorFromHex(String hex) {
  final rgb = int.parse(hex.replaceFirst('#', ''), radix: 16);
  return Color.fromARGB(255, (rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255);
}

String messagePreview(Conversation conversation) {
  final latest = conversation.latest;
  if (latest == null) return 'No messages yet';
  if (latest.isMine) return 'You: ${latest.text}';
  if (latest.senderName.isNotEmpty && latest.senderName != conversation.title) {
    return '${latest.senderName}: ${latest.text}';
  }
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
