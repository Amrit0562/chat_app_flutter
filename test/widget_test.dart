import 'package:chat_app_flutter/chat_store.dart';
import 'package:chat_app_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(ChatApp(store: ChatStore.withSamples()));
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
}
