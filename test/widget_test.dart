import 'dart:convert';

import 'package:chat_app_flutter/auth_api.dart';
import 'package:chat_app_flutter/chat_api.dart';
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

  ChatStore staffStore() {
    final now = DateTime.now();
    return ChatStore(
      conversations: [
        Conversation(
          id: 1,
          title: 'Maya Chen',
          initials: 'MC',
          color: const Color(0xFF0F766E),
          subtitle: '@maya',
          unread: 1,
          messages: [
            Message(
              id: 1,
              text: 'Are you free after 4?',
              isMine: false,
              sentAt: now.subtract(const Duration(minutes: 2)),
              senderName: 'Maya Chen',
            ),
            Message(
              id: 2,
              text: 'We can help.',
              isMine: false,
              sentAt: now.subtract(const Duration(minutes: 1)),
              senderName: 'Mina',
            ),
          ],
        ),
        Conversation(
          id: 2,
          title: 'Riley Park',
          initials: 'RP',
          color: const Color(0xFFBE123C),
          subtitle: '@riley',
          messages: [
            Message(
              id: 3,
              text: 'See you tomorrow.',
              isMine: true,
              sentAt: now.subtract(const Duration(days: 1)),
              senderName: 'Mina',
            ),
          ],
        ),
      ],
    );
  }

  Future<void> pumpApp(
    WidgetTester tester, {
    AuthApi? authApi,
    AuthSession? initialSession = signedIn,
    ChatStore? store,
    bool live = false,
    ChatApi Function(AuthSession session)? chatApiFactory,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ChatApp(
        store: live ? null : (store ?? staffStore()),
        authApi: authApi,
        chatApiFactory: chatApiFactory,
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

  test('a voice message previews as a recording', () {
    final conversation = Conversation(
      id: 4,
      title: 'Maya Chen',
      initials: 'MC',
      color: const Color(0xFF0F766E),
      subtitle: '@maya',
      messages: [
        Message(
          id: 8,
          text: '',
          isMine: true,
          sentAt: DateTime.now(),
          senderName: 'Mina',
          files: const [
            ChatFile(
              id: 3,
              type: 'audio',
              name: 'voice.m4a',
              contentType: 'audio/mp4',
              sizeBytes: 12,
              url: 'https://example.invalid/voice.m4a',
            ),
          ],
        ),
      ],
    );

    expect(messagePreview(conversation), 'You: Voice recording');
    expect(mediaKind('image/png'), 'image');
    expect(mediaKind('text/plain'), isNull);
  });

  testWidgets('opens a user thread and replies for the platform', (
    tester,
  ) async {
    await pumpApp(tester);

    expect(find.text('Chats'), findsOneWidget);
    expect(find.text('Maya Chen'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.text('Maya Chen'));
    await tester.pumpAndSettle();

    expect(find.text('Are you free after 4?'), findsOneWidget);
    expect(find.text('@maya'), findsOneWidget);
    expect(find.text('Mina'), findsOneWidget);
    expect(find.text('We can help.'), findsOneWidget);
    expect(find.byTooltip('Attach a file'), findsOneWidget);
    expect(find.byTooltip('Record a video'), findsOneWidget);
    expect(find.byTooltip('Record a voice message'), findsOneWidget);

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

  testWidgets('a user sees platform replies under one name', (tester) async {
    final now = DateTime.now();
    await pumpApp(
      tester,
      initialSession: const AuthSession(
        accessToken: 'user-token',
        userId: 9,
        username: 'sam',
        displayName: 'Sam',
        role: 'user',
        canOpenAdmin: false,
      ),
      store: ChatStore(
        conversations: [
          Conversation(
            id: 4,
            title: 'Platform Admin',
            initials: 'PA',
            color: const Color(0xFF0F766E),
            subtitle: 'Support',
            messages: [
              Message(
                id: 1,
                text: 'I need help with my order',
                isMine: true,
                sentAt: now.subtract(const Duration(minutes: 2)),
                senderName: 'Sam',
              ),
              Message(
                id: 2,
                text: 'We can help with that.',
                isMine: false,
                sentAt: now.subtract(const Duration(minutes: 1)),
                senderName: 'Platform Admin',
              ),
            ],
          ),
        ],
      ),
    );

    await tester.tap(find.text('Platform Admin'));
    await tester.pumpAndSettle();

    expect(find.text('Platform Admin'), findsNWidgets(2));
    expect(find.text('Support'), findsOneWidget);
    expect(find.text('We can help with that.'), findsOneWidget);
    expect(find.text('Mina'), findsNothing);
  });

  testWidgets('search filters the inbox', (tester) async {
    await pumpApp(tester);

    await tester.enterText(find.byType(TextField), 'Riley');
    await tester.pump();

    expect(find.text('Riley Park'), findsOneWidget);
    expect(find.text('Maya Chen'), findsNothing);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();

    expect(find.text('Maya Chen'), findsOneWidget);
  });

  testWidgets('the inbox loads and sends through the api', (tester) async {
    Map<String, dynamic>? sent;
    final api = ChatApi(
      accessToken: 'test-token',
      baseUrl: 'https://chat.baakhapaa.com',
      client: MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'GET' && path == '/api/conversations') {
          return http.Response(
            jsonEncode([
              {
                'id': 7,
                'title': 'Maya Chen',
                'initials': 'MC',
                'color': '#0F766E',
                'subtitle': '@maya',
                'unread': 1,
                'latest': {
                  'id': 3,
                  'text': 'Are you free after 4?',
                  'is_mine': false,
                  'sent_at': '2026-12-14T10:00:00Z',
                  'sender_name': 'Maya Chen',
                },
              },
            ]),
            200,
          );
        }
        if (request.method == 'GET' &&
            path == '/api/conversations/7/messages') {
          return http.Response(
            jsonEncode({
              'messages': [
                {
                  'id': 3,
                  'text': 'Are you free after 4?',
                  'is_mine': false,
                  'sent_at': '2026-12-14T10:00:00Z',
                  'sender_name': 'Maya Chen',
                },
                {
                  'id': 4,
                  'text': 'We can help.',
                  'is_mine': false,
                  'sent_at': '2026-12-14T10:05:00Z',
                  'sender_name': 'Mina',
                },
              ],
              'has_more': false,
            }),
            200,
          );
        }
        if (request.method == 'POST' && path == '/api/conversations/7/read') {
          return http.Response(
            jsonEncode({
              'id': 7,
              'title': 'Maya Chen',
              'initials': 'MC',
              'color': '#0F766E',
              'subtitle': '@maya',
              'unread': 0,
              'latest': {
                'id': 4,
                'text': 'We can help.',
                'is_mine': false,
                'sent_at': '2026-12-14T10:05:00Z',
                'sender_name': 'Mina',
              },
            }),
            200,
          );
        }
        if (request.method == 'POST' &&
            path == '/api/conversations/7/messages') {
          sent = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'id': 5,
              'text': sent!['text'],
              'is_mine': true,
              'sent_at': '2026-12-14T10:06:00Z',
              'sender_name': 'Mina',
            }),
            201,
          );
        }
        return http.Response('missing ${request.method} $path', 404);
      }),
    );

    await pumpApp(tester, live: true, chatApiFactory: (_) => api);
    await tester.pumpAndSettle();

    expect(find.text('Maya Chen'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.text('Maya Chen'));
    await tester.pumpAndSettle();

    expect(find.text('We can help.'), findsOneWidget);
    expect(find.text('Mina'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Sounds good');
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();

    expect(sent, {'text': 'Sounds good'});
    expect(find.text('Sounds good'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('You: Sounds good'), findsOneWidget);
    expect(find.text('1'), findsNothing);
  });

  testWidgets('a reply from the user appears in the open thread', (
    tester,
  ) async {
    var messageFetches = 0;
    final api = ChatApi(
      accessToken: 'test-token',
      baseUrl: 'https://chat.baakhapaa.com',
      client: MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'GET' && path == '/api/conversations') {
          return http.Response(
            jsonEncode([
              {
                'id': 7,
                'title': 'Maya Chen',
                'initials': 'MC',
                'color': '#0F766E',
                'subtitle': '@maya',
                'unread': 0,
                'latest': {
                  'id': 3,
                  'text': 'Are you free after 4?',
                  'is_mine': false,
                  'sent_at': '2026-12-14T10:00:00Z',
                  'sender_name': 'Maya Chen',
                },
              },
            ]),
            200,
          );
        }
        if (request.method == 'GET' &&
            path == '/api/conversations/7/messages') {
          messageFetches += 1;
          final messages = [
            {
              'id': 3,
              'text': 'Are you free after 4?',
              'is_mine': false,
              'sent_at': '2026-12-14T10:00:00Z',
              'sender_name': 'Maya Chen',
            },
            if (messageFetches > 1)
              {
                'id': 6,
                'text': 'I can talk at 4.',
                'is_mine': false,
                'sent_at': '2026-12-14T10:07:00Z',
                'sender_name': 'Maya Chen',
              },
          ];
          return http.Response(
            jsonEncode({'messages': messages, 'has_more': false}),
            200,
          );
        }
        if (request.method == 'POST' && path == '/api/conversations/7/read') {
          return http.Response(
            jsonEncode({
              'id': 7,
              'title': 'Maya Chen',
              'initials': 'MC',
              'color': '#0F766E',
              'subtitle': '@maya',
              'unread': 0,
              'latest': null,
            }),
            200,
          );
        }
        return http.Response('missing ${request.method} $path', 404);
      }),
    );

    await pumpApp(tester, live: true, chatApiFactory: (_) => api);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maya Chen'));
    await tester.pumpAndSettle();

    expect(find.text('Are you free after 4?'), findsOneWidget);
    expect(find.text('I can talk at 4.'), findsNothing);

    await tester.pump(liveRefreshInterval);
    await tester.pumpAndSettle();

    expect(find.text('I can talk at 4.'), findsOneWidget);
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
    expect(find.text('Sign in to message the platform.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('login-username')), 'mina');
    await tester.enterText(find.byKey(const Key('login-password')), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(url.toString(), 'https://chat.baakhapaa.com/api/auth/login');
    expect(sent, {'username': 'mina', 'password': 'secret'});
    expect(find.text('Chats'), findsOneWidget);
    expect(find.text('Mina'), findsOneWidget);
  });

  testWidgets('a regular user opens their chat panel', (tester) async {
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

    expect(find.text('Chats'), findsOneWidget);
    expect(find.text('This account cannot open the chat panel.'), findsNothing);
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
