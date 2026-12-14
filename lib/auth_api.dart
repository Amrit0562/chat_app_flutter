import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'auth_client_stub.dart' if (dart.library.io) 'auth_client_io.dart';

class AuthException implements Exception {
  const AuthException(this.message);

  final String message;
}

class AuthSession {
  const AuthSession({
    required this.accessToken,
    required this.userId,
    required this.username,
    required this.displayName,
    required this.role,
    required this.canOpenAdmin,
  });

  final String accessToken;
  final int userId;
  final String username;
  final String displayName;
  final String role;
  final bool canOpenAdmin;

  factory AuthSession.fromJson(Map<String, dynamic> json) {
    final user = json['user'];
    if (json['access_token'] is! String || user is! Map) {
      throw const AuthException('Sign-in failed. Try again.');
    }
    final profile = Map<String, dynamic>.from(user);
    final id = profile['id'];
    if (id is! int ||
        profile['username'] is! String ||
        profile['display_name'] is! String ||
        profile['role'] is! String) {
      throw const AuthException('Sign-in failed. Try again.');
    }
    return AuthSession(
      accessToken: json['access_token'] as String,
      userId: id,
      username: profile['username'] as String,
      displayName: profile['display_name'] as String,
      role: profile['role'] as String,
      canOpenAdmin: profile['can_open_admin'] == true,
    );
  }
}

class AuthApi {
  AuthApi({this.client, this.baseUrl = 'https://chat.baakhapaa.com'});

  final String baseUrl;
  final http.Client? client;

  Future<AuthSession> login({
    required String username,
    required String password,
  }) async {
    final httpClient = client ?? createAuthClient();
    final ownsClient = client == null;
    try {
      final response = await httpClient
          .post(
            Uri.parse('$baseUrl/api/auth/login'),
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'username': username.trim(),
              'password': password,
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw AuthException(_messageFrom(response));
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) {
        throw const AuthException('Sign-in failed. Try again.');
      }
      final session = AuthSession.fromJson(Map<String, dynamic>.from(decoded));
      if (!session.canOpenAdmin) {
        throw const AuthException('This account cannot open the chat panel.');
      }
      return session;
    } on AuthException {
      rethrow;
    } on TimeoutException {
      throw const AuthException('Could not reach chat.baakhapaa.com.');
    } on http.ClientException {
      throw const AuthException('Could not reach chat.baakhapaa.com.');
    } catch (error) {
      if (error.toString().contains('CERTIFICATE_VERIFY_FAILED')) {
        throw const AuthException(
          'Could not verify the server certificate for chat.baakhapaa.com.',
        );
      }
      throw const AuthException('Sign-in failed. Try again.');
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
  if (response.statusCode == 401) return 'Invalid username or password';
  return 'Sign-in failed. Try again.';
}
