import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'auth_client_stub.dart' if (dart.library.io) 'auth_client_io.dart';
import 'chat_models.dart';

class ChatException implements Exception {
  const ChatException(this.message);

  final String message;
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

  Future<List<Message>> latestMessages(int conversationId) async {
    final response = await _send(
      'GET',
      '/api/conversations/$conversationId/messages',
      query: const {'limit': '50'},
    );
    return _messagesFrom(response);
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
      final page = _messagesFrom(response);
      final decoded = jsonDecode(response.body);
      collected.add(page);
      hasMore =
          decoded is Map && decoded['has_more'] == true && page.isNotEmpty;
      before = page.isEmpty ? null : page.first.id;
    }
    return collected.reversed.expand((page) => page).toList();
  }

  List<Message> _messagesFrom(http.Response response) {
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const ChatException('Could not load messages.');
    }
    final raw = decoded['messages'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((item) => Message.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<Message> send(int conversationId, String text) async {
    final response = await _send(
      'POST',
      '/api/conversations/$conversationId/messages',
      body: {'text': text},
    );
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const ChatException('Could not send the message.');
    }
    return Message.fromJson(Map<String, dynamic>.from(decoded));
  }

  Future<Message> sendFile(
    int conversationId, {
    required List<int> bytes,
    required String filename,
    required String contentType,
    String text = '',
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
        throw ChatException(_messageFrom(response));
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) {
        throw const ChatException('Could not send the file.');
      }
      return Message.fromJson(Map<String, dynamic>.from(decoded));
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
      throw const ChatException('Could not send the file.');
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

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, String>? body,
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
      final response = await switch (method) {
        'POST' => httpClient.post(
          uri,
          headers: headers,
          body: body == null ? null : jsonEncode(body),
        ),
        _ => httpClient.get(uri, headers: headers),
      }.timeout(const Duration(seconds: 20));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ChatException(_messageFrom(response));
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

String _messageFrom(http.Response response) {
  try {
    final decoded = jsonDecode(response.body);
    if (decoded is Map && decoded['detail'] is String) {
      return decoded['detail'] as String;
    }
  } catch (_) {}
  return 'Could not update the chat.';
}
