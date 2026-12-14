import 'package:flutter/material.dart';

import 'auth_api.dart';
import 'chat_list_screen.dart';
import 'chat_store.dart';
import 'login_screen.dart';

void main() {
  runApp(ChatApp(store: ChatStore.withSamples()));
}

class ChatApp extends StatefulWidget {
  const ChatApp({
    super.key,
    required this.store,
    this.authApi,
    this.initialSession,
  });

  final ChatStore store;
  final AuthApi? authApi;
  final AuthSession? initialSession;

  @override
  State<ChatApp> createState() => _ChatAppState();
}

class _ChatAppState extends State<ChatApp> {
  late final AuthApi _authApi = widget.authApi ?? AuthApi();
  AuthSession? _session;

  @override
  void initState() {
    super.initState();
    _session = widget.initialSession;
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return MaterialApp(
      title: 'Chats',
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      home: session == null
          ? LoginScreen(
              authApi: _authApi,
              onSignedIn: (next) => setState(() => _session = next),
            )
          : ChatListScreen(
              store: widget.store,
              signedInName: session.displayName,
              onLogout: () => setState(() => _session = null),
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
