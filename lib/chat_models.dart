import 'package:flutter/material.dart';

/// Files and videos larger than this are refused, like the web chat panel.
const attachmentLimitBytes = 10 * 1024 * 1024;

/// Photos and voice notes can be this large before the server refuses them.
const uploadLimitBytes = 100 * 1024 * 1024;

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
    return ChatFile(
      id: json['id'] as int,
      type: json['type'] as String? ?? 'file',
      name: json['name'] as String?,
      contentType:
          json['content_type'] as String? ?? 'application/octet-stream',
      sizeBytes: json['size_bytes'] as int? ?? 0,
      url: json['url'] as String? ?? '',
      deletedAt: _time(json['deleted_at']),
    );
  }
}

/// The message a reply quotes, as the server summarizes it.
class MessageReply {
  const MessageReply({
    required this.id,
    required this.text,
    required this.senderName,
    this.type = 'text',
  });

  final int id;
  final String text;
  final String senderName;
  final String type;

  factory MessageReply.fromJson(Map<String, dynamic> json) {
    return MessageReply(
      id: json['id'] as int,
      text: json['text'] as String? ?? '',
      senderName: json['sender_name'] as String? ?? '',
      type: json['type'] as String? ?? 'text',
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
    this.deliveredAt,
    this.readAt,
    this.editedAt,
    this.forwarded = false,
    this.replyTo,
  });

  final int id;
  final String text;
  final bool isMine;
  final DateTime sentAt;
  final String senderName;
  final List<ChatFile> files;
  final DateTime? deliveredAt;
  final DateTime? readAt;
  final DateTime? editedAt;
  final bool forwarded;
  final MessageReply? replyTo;

  /// The first file still stored on this message, if any.
  ChatFile? get file {
    for (final item in files) {
      if (!item.isDeleted) return item;
    }
    return null;
  }

  /// `text` for a plain message, or the kind of file it carries.
  String get type => file?.type ?? 'text';

  bool get isText => file == null;

  /// What the sender wrote under a file, without the file name echoed back.
  String get caption {
    final attached = file;
    if (attached == null) return text;
    if (attached.type == 'file' && text == attached.name) return '';
    return text;
  }

  Message copyWith({String? text, DateTime? editedAt}) {
    return Message(
      id: id,
      text: text ?? this.text,
      isMine: isMine,
      sentAt: sentAt,
      senderName: senderName,
      files: files,
      deliveredAt: deliveredAt,
      readAt: readAt,
      editedAt: editedAt ?? this.editedAt,
      forwarded: forwarded,
      replyTo: replyTo,
    );
  }

  /// Everything that changes how the bubble looks. Two copies with the same
  /// signature render the same.
  String get signature => [
    id,
    text,
    editedAt?.millisecondsSinceEpoch,
    readAt?.millisecondsSinceEpoch,
    deliveredAt?.millisecondsSinceEpoch,
    forwarded,
    replyTo?.id,
    replyTo?.text,
    for (final item in files) '${item.id}:${item.url}:${item.isDeleted}',
  ].join('|');

  factory Message.fromJson(Map<String, dynamic> json) {
    final rawFiles = json['files'];
    final reply = json['reply_to'];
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
      deliveredAt: _time(json['delivered_at']),
      readAt: _time(json['read_at']),
      editedAt: _time(json['edited_at']),
      forwarded: json['forwarded'] == true,
      replyTo: reply is Map
          ? MessageReply.fromJson(Map<String, dynamic>.from(reply))
          : null,
    );
  }
}

DateTime? _time(Object? value) {
  if (value is! String || value.isEmpty) return null;
  return DateTime.tryParse(value)?.toLocal();
}

/// One page of a thread, oldest first.
class MessagePage {
  const MessagePage(this.messages, {required this.hasMore});

  final List<Message> messages;
  final bool hasMore;
}

/// Someone a sub admin can forward a message to.
class ChatContact {
  const ChatContact({
    required this.userId,
    required this.name,
    this.conversationId,
  });

  final int userId;
  final String name;
  final int? conversationId;

  factory ChatContact.fromJson(Map<String, dynamic> json) {
    return ChatContact(
      userId: json['user_id'] as int,
      name: shownName(json['display_name'] as String? ?? ''),
      conversationId: json['conversation_id'] as int?,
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

  Message? get latest => _messages.isEmpty ? _latest : _messages.last;

  Message? byMessageId(int id) {
    for (final message in _messages) {
      if (message.id == id) return message;
    }
    return null;
  }

  bool addMessage(Message message) {
    final index = _messages.indexWhere((item) => item.id == message.id);
    if (index >= 0) {
      if (_messages[index].signature == message.signature) return false;
      _messages[index] = message;
      return true;
    }
    _messages.add(message);
    _messages.sort((a, b) => a.id.compareTo(b.id));
    messagesReady = true;
    return true;
  }

  /// Fold newer copies into the thread. Returns true when anything changed.
  bool merge(List<Message> incoming) {
    var changed = false;
    for (final message in incoming) {
      if (addMessage(message)) changed = true;
    }
    return changed;
  }

  /// Which request last saw each message on the server. Only a message the
  /// server confirmed before a request started can count as deleted when that
  /// request no longer returns it; one just sent may not be in it yet.
  final Map<int, int> _confirmedBy = {};

  bool _goneSince(Message message, int request) {
    final seen = _confirmedBy[message.id];
    return seen != null && seen < request;
  }

  void _confirm(Iterable<Message> messages, int request) {
    for (final message in messages) {
      final seen = _confirmedBy[message.id];
      if (seen == null || seen < request) _confirmedBy[message.id] = request;
    }
  }

  /// Make the loaded window match the latest page from the server. A message
  /// that the server no longer returns inside that window was deleted.
  bool reconcile(MessagePage page, {int request = 0}) {
    var changed = merge(page.messages);
    _confirm(page.messages, request);
    final floor = page.hasMore && page.messages.isNotEmpty
        ? page.messages.first.id
        : null;
    final kept = {for (final message in page.messages) message.id};
    final before = _messages.length;
    _messages.removeWhere((message) {
      if (kept.contains(message.id)) return false;
      if (floor != null && message.id < floor) return false;
      return _goneSince(message, request);
    });
    if (_messages.length != before) changed = true;
    if (_messages.isEmpty) _latest = null;
    return changed;
  }

  bool replaceMessage(Message message) => addMessage(message);

  bool removeMessage(int id) {
    final before = _messages.length;
    _messages.removeWhere((message) => message.id == id);
    if (_messages.isEmpty) _latest = null;
    return _messages.length != before;
  }

  void setMessages(List<Message> messages, {int request = 0}) {
    _messages
      ..clear()
      ..addAll(messages);
    _confirmedBy.clear();
    _confirm(messages, request);
    if (messages.isNotEmpty) _latest = messages.last;
    messagesReady = true;
  }

  /// Take the latest message the inbox reports. A loaded message newer than
  /// it, which the server had already confirmed, was deleted somewhere else.
  void adoptLatest(Message? message, {int request = 0}) {
    final latestId = message?.id ?? 0;
    _messages.removeWhere(
      (item) => item.id > latestId && _goneSince(item, request),
    );
    if (message == null) {
      if (_messages.isEmpty) _latest = null;
      return;
    }
    _confirm([message], request);
    if (_messages.isEmpty) {
      _latest = message;
      return;
    }
    merge([message]);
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
      latest: latest is Map
          ? Message.fromJson(Map<String, dynamic>.from(latest))
          : null,
    );
  }
}

Color colorFromHex(String hex) {
  final rgb = int.parse(hex.replaceFirst('#', ''), radix: 16);
  return Color.fromARGB(255, (rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255);
}

/// Photo, Video, Voice message, or the file name.
String kindLabel(String type, [String? name]) {
  return switch (type) {
    'image' => 'Photo',
    'video' => 'Video',
    'audio' => 'Voice message',
    _ => (name == null || name.isEmpty) ? 'File' : name,
  };
}

/// One line that stands for a message in a reply, the info sheet, or a list.
String previewText(Message message) {
  final attached = message.file;
  if (attached == null) return message.text;
  final label = kindLabel(attached.type, attached.name);
  final caption = message.caption.trim();
  return caption.isNotEmpty ? '$label: $caption' : label;
}

String messageBody(Message message) => previewText(message);

String mediaLabel(String type) => kindLabel(type);

/// image, audio, or video for media the thread plays inline, otherwise null.
String? mediaKind(String contentType) {
  final type = contentType.split('/').first;
  return switch (type) {
    'image' || 'audio' || 'video' => type,
    _ => null,
  };
}

/// The kind of message a file becomes: image, audio, video, or file.
String fileKind(String contentType) => mediaKind(contentType) ?? 'file';

/// Files and videos over 10 MB are refused. Photos and voice notes are not.
bool attachmentAllowed(int size, String type) {
  if (type != 'file' && type != 'video') return size <= uploadLimitBytes;
  return size <= attachmentLimitBytes;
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
    'ogg' => 'audio/ogg',
    'mp4' => 'video/mp4',
    'mov' => 'video/quicktime',
    'webm' => 'video/webm',
    'mkv' => 'video/x-matroska',
    '3gp' => 'video/3gpp',
    'pdf' => 'application/pdf',
    'doc' => 'application/msword',
    'docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls' => 'application/vnd.ms-excel',
    'xlsx' =>
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'txt' => 'text/plain',
    'zip' => 'application/zip',
    _ => declared ?? 'application/octet-stream',
  };
}

/// The inbox line: `You: …` on your own latest message.
String messagePreview(Conversation conversation) {
  final latest = conversation.latest;
  if (latest == null) return 'No messages yet';
  final body = previewText(latest);
  return latest.isMine ? 'You: $body' : body;
}

String shownName(String value) {
  final name = value.trim();
  if (name.isEmpty) return 'Chat';
  return name[0].toUpperCase() + name.substring(1);
}

String initialOf(String name) {
  final trimmed = name.trim();
  return trimmed.isEmpty ? '?' : trimmed[0].toUpperCase();
}

String _two(int value) => value.toString().padLeft(2, '0');

/// 24-hour clock time, as the web panel shows it under each bubble.
String sentTime(DateTime time) => '${_two(time.hour)}:${_two(time.minute)}';

int _daysAgo(DateTime time) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(time.year, time.month, time.day);
  return today.difference(day).inHours ~/ 24;
}

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

String _numericDate(DateTime time) => '${time.month}/${time.day}/${time.year}';

/// Today, Yesterday, a weekday this week, or the date.
String dayLabel(DateTime time) {
  final days = _daysAgo(time);
  if (days == 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days > 1 && days < 7) return _weekdays[time.weekday - 1];
  return _numericDate(time);
}

/// The inbox time: the clock today, then Yesterday, a weekday, or the date.
String listTime(DateTime time) {
  final days = _daysAgo(time);
  if (days == 0) return sentTime(time);
  if (days == 1) return 'Yesterday';
  if (days > 1 && days < 7) return _weekdays[time.weekday - 1];
  return _numericDate(time);
}

String formatChatTime(DateTime time) => listTime(time);

/// `Today, 14:05` for the message info sheet.
String clockLabel(DateTime time) => '${dayLabel(time)}, ${sentTime(time)}';

bool sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Sent, then Seen once the other side opens the thread.
String receiptText(Message message) {
  final read = message.readAt;
  return '${read != null ? 'Seen' : 'Sent'} ${sentTime(read ?? message.sentAt)}';
}

String fileSize(int bytes) {
  if (bytes < 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    final kb = (bytes / 1024).round();
    return '${kb < 1 ? 1 : kb} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String fileExtension(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return 'FILE';
  final part = name.substring(dot + 1);
  return (part.length > 4 ? part.substring(0, 4) : part).toUpperCase();
}

/// `m:ss` for voice notes and videos.
String clock(Duration duration) {
  final total = duration.inSeconds < 0 ? 0 : duration.inSeconds;
  return '${total ~/ 60}:${_two(total % 60)}';
}
