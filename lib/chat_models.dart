import 'package:flutter/material.dart';

class ChatFile {
  const ChatFile({
    required this.id,
    required this.type,
    required this.name,
    required this.contentType,
    required this.sizeBytes,
    required this.url,
    this.deletedAt,
  });

  final int id;
  final String type;
  final String? name;
  final String contentType;
  final int sizeBytes;
  final String url;
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;

  factory ChatFile.fromJson(Map<String, dynamic> json) {
    final deleted = json['deleted_at'];
    return ChatFile(
      id: json['id'] as int,
      type: json['type'] as String? ?? 'file',
      name: json['name'] as String?,
      contentType:
          json['content_type'] as String? ?? 'application/octet-stream',
      sizeBytes: json['size_bytes'] as int? ?? 0,
      url: json['url'] as String? ?? '',
      deletedAt: deleted is String ? DateTime.parse(deleted).toLocal() : null,
    );
  }
}

class Message {
  const Message({
    required this.id,
    required this.text,
    required this.isMine,
    required this.sentAt,
    required this.senderName,
    this.files = const [],
  });

  final int id;
  final String text;
  final bool isMine;
  final DateTime sentAt;
  final String senderName;
  final List<ChatFile> files;

  factory Message.fromJson(Map<String, dynamic> json) {
    final rawFiles = json['files'];
    return Message(
      id: json['id'] as int,
      text: json['text'] as String? ?? '',
      isMine: json['is_mine'] == true,
      sentAt: DateTime.parse(json['sent_at'] as String).toLocal(),
      senderName: json['sender_name'] as String? ?? '',
      files: rawFiles is List
          ? rawFiles
                .whereType<Map>()
                .map(
                  (item) => ChatFile.fromJson(Map<String, dynamic>.from(item)),
                )
                .toList()
          : const [],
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

String messageBody(Message message) {
  if (message.text.isNotEmpty) return message.text;
  for (final file in message.files) {
    if (!file.isDeleted) return mediaLabel(file.type);
  }
  return '';
}

String mediaLabel(String type) {
  return switch (type) {
    'image' => 'Image',
    'audio' => 'Voice recording',
    'video' => 'Video',
    _ => 'File',
  };
}

String? mediaKind(String contentType) {
  final type = contentType.split('/').first;
  return switch (type) {
    'image' || 'audio' || 'video' => type,
    _ => null,
  };
}

String contentTypeFor(String name, String? mime) {
  final declared = mime?.split(';').first.trim().toLowerCase();
  if (declared != null &&
      declared.contains('/') &&
      declared != 'application/octet-stream') {
    return declared;
  }
  final dot = name.lastIndexOf('.');
  final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  return switch (ext) {
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'gif' => 'image/gif',
    'webp' => 'image/webp',
    'heic' => 'image/heic',
    'mp3' => 'audio/mpeg',
    'm4a' => 'audio/mp4',
    'aac' => 'audio/aac',
    'wav' => 'audio/wav',
    'mp4' => 'video/mp4',
    'mov' => 'video/quicktime',
    'webm' => 'video/webm',
    'mkv' => 'video/x-matroska',
    '3gp' => 'video/3gpp',
    _ => declared ?? 'application/octet-stream',
  };
}

String messagePreview(Conversation conversation) {
  final latest = conversation.latest;
  if (latest == null) return 'No messages yet';
  final body = messageBody(latest);
  if (latest.isMine) return 'You: $body';
  if (latest.senderName.isNotEmpty && latest.senderName != conversation.title) {
    return '${latest.senderName}: $body';
  }
  return body;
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
