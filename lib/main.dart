import 'dart:async';

import 'package:flutter/material.dart';

import 'auth_api.dart';
import 'chat_api.dart';
import 'chat_list_screen.dart';
import 'chat_store.dart';
import 'login_screen.dart';

void main() {
  runApp(const ChatApp());
}

class ChatApp extends StatefulWidget {
  const ChatApp({
    super.key,
    this.store,
    this.authApi,
    this.chatApiFactory,
    this.initialSession,
  });

  final ChatStore? store;
  final AuthApi? authApi;
  final ChatApi Function(AuthSession session)? chatApiFactory;
  final AuthSession? initialSession;

  @override
  State<ChatApp> createState() => _ChatAppState();
}

class _ChatAppState extends State<ChatApp> {
  late final AuthApi _authApi = widget.authApi ?? AuthApi();
  AuthSession? _session;
  ChatStore? _liveStore;

  @override
  void initState() {
    super.initState();
    _session = widget.initialSession;
    final session = _session;
    if (session != null && widget.store == null) {
      _liveStore = _storeFor(session);
      unawaited(_liveStore!.refresh());
    }
  }

  ChatApi _apiFor(AuthSession session) {
    final factory = widget.chatApiFactory;
    if (factory != null) return factory(session);
    return ChatApi(accessToken: session.accessToken, baseUrl: _authApi.baseUrl);
  }

  ChatStore _storeFor(AuthSession session) => ChatStore(
    api: _apiFor(session),
    canForward: session.role == 'sub_admin',
  );

  void _signIn(AuthSession session) {
    final live = widget.store == null ? _storeFor(session) : null;
    setState(() {
      _session = session;
      _liveStore = live;
    });
    if (live != null) unawaited(live.refresh());
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    final store = widget.store ?? _liveStore;
    return MaterialApp(
      title: 'Chats',
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      home: session == null || store == null
          ? LoginScreen(authApi: _authApi, onSignedIn: _signIn)
          : ChatListScreen(
              store: store,
              signedInName: session.displayName,
              onLogout: () => setState(() {
                _session = null;
                _liveStore = null;
              }),
            ),
    );
  }
}

ThemeData _buildTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF0F6E6B),
    brightness: brightness,
  );

  final rounded = OutlineInputBorder(
    borderRadius: BorderRadius.circular(24),
    borderSide: BorderSide.none,
  );

  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      centerTitle: false,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerHighest,
      hintStyle: TextStyle(color: scheme.onSurfaceVariant),
      border: rounded,
      enabledBorder: rounded,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(24),
        borderSide: BorderSide(color: scheme.primary, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    ),
  );
}
