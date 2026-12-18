import 'dart:convert';

import 'package:chat_app_flutter/auth_api.dart';
import 'package:chat_app_flutter/chat_api.dart';
import 'package:chat_app_flutter/chat_store.dart';
import 'package:chat_app_flutter/chat_thread_screen.dart';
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

    expect(messagePreview(conversation), 'You: Voice message');
    expect(mediaKind('image/png'), 'image');
    expect(mediaKind('text/plain'), isNull);
    expect(fileKind('application/pdf'), 'file');
  });

  test('menus, receipts, and limits follow the web panel', () {
    final now = DateTime.now();
    final text = Message(
      id: 1,
      text: 'Hi',
      isMine: true,
      sentAt: DateTime(now.year, now.month, now.day, 9, 5),
      senderName: 'Mina',
    );
    final photo = Message(
      id: 2,
      text: 'Receipt',
      isMine: false,
      sentAt: now,
      senderName: 'Maya',
      files: const [
        ChatFile(
          id: 1,
          type: 'image',
          name: 'r.png',
          contentType: 'image/png',
          sizeBytes: 2048,
          url: 'https://example.invalid/r.png',
        ),
      ],
    );

    expect(menuLabels(text, canForward: true), [
      'Message info',
      'Reply',
      'Copy',
      'Edit',
      'Forward',
      'Delete',
    ]);
    expect(menuLabels(photo, canForward: false), ['Reply', 'Download']);
    expect(previewText(photo), 'Photo: Receipt');
    expect(receiptText(text), 'Sent 09:05');
    expect(dayLabel(now), 'Today');
    expect(dayLabel(now.subtract(const Duration(days: 1))), 'Yesterday');
    expect(fileSize(2048), '2 KB');
    expect(attachmentAllowed(11 * 1024 * 1024, 'video'), isFalse);
    expect(attachmentAllowed(11 * 1024 * 1024, 'image'), isTrue);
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
    expect(find.text('Mina'), findsNothing);
    expect(find.text('We can help.'), findsOneWidget);
    expect(find.byTooltip('Attach a photo, video, or file'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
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

    expect(find.text('Platform Admin'), findsOneWidget);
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
    var unread = 1;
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
                'unread': unread,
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
          unread = 0;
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
    expect(find.text('Mina'), findsNothing);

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

  group('thread actions', () {
    late List<Map<String, dynamic>> stored;
    late List<String> calls;
    late Map<String, dynamic>? lastBody;

    Map<String, dynamic> row(
      int id,
      String text, {
      bool mine = false,
      String? readAt,
      String? editedAt,
      Map<String, dynamic>? replyTo,
    }) => {
      'id': id,
      'text': text,
      'is_mine': mine,
      'sent_at': DateTime.now().toUtc().toIso8601String(),
      'sender_name': mine ? 'Mina' : 'Maya Chen',
      'read_at': readAt,
      'edited_at': editedAt,
      'reply_to': replyTo,
    };

    ChatApi fakeServer() {
      return ChatApi(
        accessToken: 'test-token',
        client: MockClient((request) async {
          final path = request.url.path;
          calls.add('${request.method} $path');
          if (request.body.isNotEmpty) {
            lastBody = jsonDecode(request.body) as Map<String, dynamic>;
          }
          final conversation = {
            'id': 7,
            'title': 'Maya Chen',
            'initials': 'MC',
            'color': '#0F766E',
            'subtitle': '@maya',
            'unread': 0,
            'latest': stored.isEmpty ? null : stored.last,
          };
          if (request.method == 'GET' && path == '/api/conversations') {
            return http.Response(jsonEncode([conversation]), 200);
          }
          if (request.method == 'GET' &&
              path == '/api/conversations/7/messages') {
            return http.Response(
              jsonEncode({'messages': stored, 'has_more': false}),
              200,
            );
          }
          if (path == '/api/conversations/7/read') {
            return http.Response(jsonEncode(conversation), 200);
          }
          if (request.method == 'POST' &&
              path == '/api/conversations/7/messages') {
            final replyId = lastBody!['reply_to_id'];
            final quoted = stored.where((item) => item['id'] == replyId);
            final created = row(
              (stored.last['id'] as int) + 1,
              lastBody!['text'] as String,
              mine: true,
              replyTo: quoted.isEmpty
                  ? null
                  : {
                      'id': replyId,
                      'text': quoted.first['text'],
                      'sender_name': quoted.first['sender_name'],
                      'type': 'text',
                    },
            );
            stored.add(created);
            return http.Response(jsonEncode(created), 201);
          }
          final match = RegExp(
            r'^/api/conversations/7/messages/(\d+)$',
          ).firstMatch(path);
          if (match != null) {
            final id = int.parse(match.group(1)!);
            final index = stored.indexWhere((item) => item['id'] == id);
            if (request.method == 'DELETE') {
              stored.removeAt(index);
              return http.Response('', 204);
            }
            stored[index] = {
              ...stored[index],
              'text': lastBody!['text'],
              'edited_at': DateTime.now().toUtc().toIso8601String(),
            };
            return http.Response(jsonEncode(stored[index]), 200);
          }
          if (path == '/api/admin/inbox') {
            return http.Response(
              jsonEncode([
                {
                  'user_id': 3,
                  'conversation_id': 7,
                  'display_name': 'maya Chen',
                  'username': 'maya',
                  'unread': 0,
                },
                {
                  'user_id': 4,
                  'conversation_id': 8,
                  'display_name': 'Riley Park',
                  'username': 'riley',
                  'unread': 0,
                },
              ]),
              200,
            );
          }
          if (path == '/api/admin/chat-messages/native-3/forward') {
            return http.Response(jsonEncode({'forwarded': 1}), 200);
          }
          return http.Response('missing ${request.method} $path', 404);
        }),
      );
    }

    setUp(() {
      calls = [];
      lastBody = null;
      stored = [
        row(3, 'Are you free after 4?'),
        row(4, 'We can help.', mine: true),
      ];
    });

    Future<void> openThread(WidgetTester tester) async {
      final api = fakeServer();
      await tester.pumpWidget(
        ChatApp(
          initialSession: signedIn,
          chatApiFactory: (_) => api,
        ),
      );
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Maya Chen'));
      await tester.pumpAndSettle();
    }

    Future<void> chooseAction(
      WidgetTester tester,
      String text,
      String label,
    ) async {
      await tester.longPress(find.text(text));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    testWidgets('reply quotes the message and sends its id', (tester) async {
      await openThread(tester);
      expect(find.textContaining('Sent '), findsOneWidget);

      await chooseAction(tester, 'Are you free after 4?', 'Reply');
      expect(find.text('Replying to Maya Chen'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Yes, after 4');
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();

      expect(lastBody, {'text': 'Yes, after 4', 'reply_to_id': 3});
      expect(find.text('Replying to Maya Chen'), findsNothing);
      expect(find.text('Yes, after 4'), findsOneWidget);
      expect(find.text('Are you free after 4?'), findsNWidgets(2));
    });

    testWidgets('edit changes your own message in place', (tester) async {
      await openThread(tester);

      await chooseAction(tester, 'We can help.', 'Edit');
      expect(find.text('Edit message'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'We can help today.');
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();

      expect(calls, contains('PATCH /api/conversations/7/messages/4'));
      expect(find.text('We can help today.'), findsOneWidget);
      expect(find.text('Edited'), findsOneWidget);
    });

    testWidgets('delete asks first, then removes it for everyone', (
      tester,
    ) async {
      await openThread(tester);

      await chooseAction(tester, 'We can help.', 'Delete');
      expect(find.text('Delete message?'), findsOneWidget);
      await tester.tap(find.text('Delete for everyone'));
      await tester.pumpAndSettle();

      expect(calls, contains('DELETE /api/conversations/7/messages/4'));
      expect(find.text('We can help.'), findsNothing);
      expect(find.text('Message deleted'), findsOneWidget);
    });

    testWidgets('a sub admin forwards to another user', (tester) async {
      await openThread(tester);

      await chooseAction(tester, 'Are you free after 4?', 'Forward');
      expect(find.text('Maya Chen (this chat)'), findsOneWidget);
      await tester.tap(find.text('Riley Park'));
      await tester.pump();
      expect(find.text('1 selected'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Forward'));
      await tester.pumpAndSettle();

      expect(lastBody, {
        'user_ids': [4],
      });
      expect(find.text('Forwarded to Riley Park'), findsOneWidget);
    });

    testWidgets('live sync shows Seen, edits, and deletions from elsewhere', (
      tester,
    ) async {
      await openThread(tester);
      expect(find.textContaining('Sent '), findsOneWidget);

      stored[0] = {...stored[0], 'text': 'Free after 5?'};
      stored[1] = {
        ...stored[1],
        'read_at': DateTime.now().toUtc().toIso8601String(),
      };
      await tester.pump(liveRefreshInterval);
      await tester.pumpAndSettle();
      expect(find.text('Free after 5?'), findsOneWidget);
      expect(find.textContaining('Seen '), findsOneWidget);

      stored.removeAt(1);
      await tester.pump(liveRefreshInterval);
      await tester.pumpAndSettle();
      expect(find.text('We can help.'), findsNothing);
      expect(find.textContaining('Seen '), findsNothing);
    });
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
