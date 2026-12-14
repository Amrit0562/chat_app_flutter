import 'dart:convert';

import 'package:chat_app_flutter/auth_api.dart';
import 'package:chat_app_flutter/chat_store.dart';
import 'package:chat_app_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const signedIn = AuthSession(
    accessToken: 'test-token',
    userId: 1,
    username: 'mina',
    displayName: 'Mina',
    role: 'sub_admin',
    canOpenAdmin: true,
  );

  Future<void> pumpApp(
    WidgetTester tester, {
    AuthApi? authApi,
    AuthSession? initialSession = signedIn,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ChatApp(
        store: ChatStore.withSamples(),
        authApi: authApi,
        initialSession: initialSession,
      ),
    );
  }

  Map<String, dynamic> userBody({
    required bool canOpenAdmin,
    String role = 'sub_admin',
  }) {
    return {
      'access_token': 'token',
      'token_type': 'bearer',
      'expires_in': 3600,
      'user': {
        'id': 2,
        'username': 'mina',
        'email': 'mina@baakhapaa.com',
        'display_name': 'Mina',
        'role': role,
        'is_active': true,
        'full_backend_access': false,
        'can_open_admin': canOpenAdmin,
        'created_at': '2026-12-14T00:00:00Z',
      },
    };
  }

  testWidgets('opens a chat and sends a message', (tester) async {
    await pumpApp(tester);

    expect(find.text('Chats'), findsOneWidget);
    expect(find.text('Maya Chen'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.text('Maya Chen'));
    await tester.pumpAndSettle();

    expect(find.text('Are you free after 4?'), findsOneWidget);
    expect(find.text('Active now'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Sounds good');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();

    expect(find.text('Sounds good'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('You: Sounds good'), findsOneWidget);
    expect(find.text('1'), findsNothing);
  });

  testWidgets('search filters the chat list', (tester) async {
    await pumpApp(tester);

    await tester.enterText(find.byType(TextField), 'Riley');
    await tester.pump();

    expect(find.text('Riley Park'), findsOneWidget);
    expect(find.text('Maya Chen'), findsNothing);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();

    expect(find.text('Maya Chen'), findsOneWidget);
  });

  testWidgets('sub-admin login opens the chat panel', (tester) async {
    Map<String, dynamic>? sent;
    Uri? url;
    final api = AuthApi(
      client: MockClient((request) async {
        url = request.url;
        sent = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(jsonEncode(userBody(canOpenAdmin: true)), 200);
      }),
    );

    await pumpApp(tester, authApi: api, initialSession: null);
    expect(find.text('Chat panel'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('login-username')), 'mina');
    await tester.enterText(find.byKey(const Key('login-password')), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(url.toString(), 'https://chat.baakhapaa.com/api/auth/login');
    expect(sent, {'username': 'mina', 'password': 'secret'});
    expect(find.text('Chats'), findsOneWidget);
    expect(find.text('Mina'), findsOneWidget);
  });

  testWidgets('a regular user stays on the login screen', (tester) async {
    final api = AuthApi(
      client: MockClient((request) async {
        return http.Response(
          jsonEncode(userBody(canOpenAdmin: false, role: 'user')),
          200,
        );
      }),
    );

    await pumpApp(tester, authApi: api, initialSession: null);
    await tester.enterText(find.byKey(const Key('login-username')), 'sam');
    await tester.enterText(find.byKey(const Key('login-password')), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(
      find.text('This account cannot open the chat panel.'),
      findsOneWidget,
    );
    expect(find.text('Chats'), findsNothing);
  });

  testWidgets('invalid credentials stay on the login screen', (tester) async {
    final api = AuthApi(
      client: MockClient((request) async {
        return http.Response(
          jsonEncode({'detail': 'Invalid username or password'}),
          401,
        );
      }),
    );

    await pumpApp(tester, authApi: api, initialSession: null);
    await tester.enterText(find.byKey(const Key('login-username')), 'mina');
    await tester.enterText(find.byKey(const Key('login-password')), 'wrong');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('Invalid username or password'), findsOneWidget);
    expect(find.text('Chats'), findsNothing);
  });
}
