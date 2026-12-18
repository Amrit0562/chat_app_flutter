import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'auth_client_stub.dart' if (dart.library.io) 'auth_client_io.dart';
import 'chat_models.dart';

class ChatException implements Exception {
  const ChatException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ChatApi {
  ChatApi({
    required this.accessToken,
    this.client,
    this.baseUrl = 'https://chat.baakhapaa.com',
  });

  final String accessToken;
  final String baseUrl;
  final http.Client? client;

  Future<List<Conversation>> listConversations() async {
    final response = await _send('GET', '/api/conversations');
    final decoded = jsonDecode(response.body);
    if (decoded is! List) {
      throw const ChatException('Could not load chats.');
    }
    return decoded
        .whereType<Map>()
        .map((item) => Conversation.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  /// The newest messages on a thread, used to keep an open thread live.
  Future<MessagePage> latestPage(int conversationId) async {
    final response = await _send(
      'GET',
      '/api/conversations/$conversationId/messages',
      query: const {'limit': '50'},
    );
    return _pageFrom(response);
  }

  Future<List<Message>> latestMessages(int conversationId) async {
    return (await latestPage(conversationId)).messages;
  }

  Future<List<Message>> messages(int conversationId) async {
    final collected = <List<Message>>[];
    int? before;
    var hasMore = true;
    while (hasMore && collected.length < 20) {
      final query = <String, String>{'limit': '200'};
      if (before != null) query['before'] = '$before';
      final response = await _send(
        'GET',
        '/api/conversations/$conversationId/messages',
        query: query,
      );
      final page = _pageFrom(response);
      collected.add(page.messages);
      hasMore = page.hasMore && page.messages.isNotEmpty;
      before = page.messages.isEmpty ? null : page.messages.first.id;
    }
    return collected.reversed.expand((page) => page).toList();
  }

  MessagePage _pageFrom(http.Response response) {
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const ChatException('Could not load messages.');
    }
    final raw = decoded['messages'];
    final messages = raw is List
        ? raw
              .whereType<Map>()
              .map((item) => Message.fromJson(Map<String, dynamic>.from(item)))
              .toList()
        : <Message>[];
    return MessagePage(messages, hasMore: decoded['has_more'] == true);
  }

  Future<Message> send(int conversationId, String text, {int? replyToId}) async {
    final response = await _send(
      'POST',
      '/api/conversations/$conversationId/messages',
      body: {'text': text, 'reply_to_id': ?replyToId},
    );
    return _messageFrom(response, 'Could not send the message.');
  }

  Future<Message> edit(int conversationId, int messageId, String text) async {
    final response = await _send(
      'PATCH',
      '/api/conversations/$conversationId/messages/$messageId',
      body: {'text': text},
    );
    return _messageFrom(response, 'The message could not be edited.');
  }

  Future<void> delete(int conversationId, int messageId) async {
    await _send(
      'DELETE',
      '/api/conversations/$conversationId/messages/$messageId',
    );
  }

  /// Users a sub admin can forward to, from the same inbox the web panel uses.
  Future<List<ChatContact>> contacts() async {
    final response = await _send('GET', '/api/admin/inbox');
    final decoded = jsonDecode(response.body);
    if (decoded is! List) {
      throw const ChatException('The chat list could not be loaded.');
    }
    return decoded
        .whereType<Map>()
        .map((item) => ChatContact.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  /// Forward a message, with its photo, video, or file, to other users.
  Future<int> forward(int messageId, List<int> userIds) async {
    final response = await _send(
      'POST',
      '/api/admin/chat-messages/native-$messageId/forward',
      body: {'user_ids': userIds},
    );
    final decoded = jsonDecode(response.body);
    if (decoded is Map && decoded['forwarded'] is int) {
      return decoded['forwarded'] as int;
    }
    return userIds.length;
  }

  Future<Message> sendFile(
    int conversationId, {
    required List<int> bytes,
    required String filename,
    required String contentType,
    String text = '',
    int? replyToId,
  }) async {
    final httpClient = client ?? createAuthClient();
    final ownsClient = client == null;
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl/api/conversations/$conversationId/messages/files'),
      );
      request.headers['Accept'] = 'application/json';
      request.headers['Authorization'] = 'Bearer $accessToken';
      request.fields['text'] = text;
      if (replyToId != null) request.fields['reply_to_id'] = '$replyToId';
      request.files.add(
        http.MultipartFile.fromBytes(
          'file',
          bytes,
          filename: filename,
          contentType: MediaType.parse(contentType),
        ),
      );
      final streamed = await httpClient
          .send(request)
          .timeout(const Duration(seconds: 60));
      final response = await http.Response.fromStream(streamed);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ChatException(_errorFrom(response));
      }
      return _messageFrom(response, 'The file could not be sent.');
    } on ChatException {
      rethrow;
    } on TimeoutException {
      throw ChatException('Could not reach $baseUrl.');
    } on http.ClientException {
      throw ChatException('Could not reach $baseUrl.');
    } catch (error) {
      if (error.toString().contains('CERTIFICATE_VERIFY_FAILED')) {
        throw const ChatException('Could not verify the server certificate.');
      }
      throw const ChatException('The file could not be sent.');
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  Future<Conversation> markRead(int conversationId) async {
    final response = await _send(
      'POST',
      '/api/conversations/$conversationId/read',
    );
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const ChatException('Could not update this chat.');
    }
    return Conversation.fromJson(Map<String, dynamic>.from(decoded));
  }

  Message _messageFrom(http.Response response, String fallback) {
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) throw ChatException(fallback);
    return Message.fromJson(Map<String, dynamic>.from(decoded));
  }

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
  }) async {
    final httpClient = client ?? createAuthClient();
    final ownsClient = client == null;
    try {
      final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
      final headers = {
        'Accept': 'application/json',
        'Authorization': 'Bearer $accessToken',
        if (body != null) 'Content-Type': 'application/json',
      };
      final encoded = body == null ? null : jsonEncode(body);
      final response = await switch (method) {
        'POST' => httpClient.post(uri, headers: headers, body: encoded),
        'PATCH' => httpClient.patch(uri, headers: headers, body: encoded),
        'DELETE' => httpClient.delete(uri, headers: headers),
        _ => httpClient.get(uri, headers: headers),
      }.timeout(const Duration(seconds: 20));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ChatException(_errorFrom(response));
      }
      return response;
    } on ChatException {
      rethrow;
    } on TimeoutException {
      throw ChatException('Could not reach $baseUrl.');
    } on http.ClientException {
      throw ChatException('Could not reach $baseUrl.');
    } catch (error) {
      if (error.toString().contains('CERTIFICATE_VERIFY_FAILED')) {
        throw const ChatException('Could not verify the server certificate.');
      }
      throw const ChatException('Could not reach the chat platform.');
    } finally {
      if (ownsClient) httpClient.close();
    }
  }
}

String _errorFrom(http.Response response) {
  try {
    final decoded = jsonDecode(response.body);
    if (decoded is Map) {
      final detail = decoded['detail'];
      if (detail is String) return detail;
      if (detail is List && detail.isNotEmpty) {
        final first = detail.first;
        if (first is Map && first['msg'] is String) {
          return (first['msg'] as String).replaceFirst('Value error, ', '');
        }
      }
    }
  } catch (_) {}
  return 'Could not update the chat.';
}
