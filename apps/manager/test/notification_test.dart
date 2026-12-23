import 'package:design_system/design_system.dart' hide find;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final manager in [true, false]) {
    testWidgets(
      'local notification control for ${manager ? "manager" : "worker"}',
      (t) async {
        final calls = <String>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(runtime, (call) async {
          calls.add(call.method);
          if (call.method == 'testNotification') {
            return manager ? 'sent' : 'silent';
          }
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(runtime, null));
        final session = Session(manager);
        addTearDown(session.dispose);
        session.data = {'username': 'test'};
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) =>
                    ListView(children: account(context, session)),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final testButton = find.text('اختبار صوت الإشعار');
        if (demo) {
          expect(testButton, findsNothing);
          return;
        }
        await t.tap(testButton);
        await t.pumpAndSettle();
        expect(calls.where((m) => m == 'testNotification'), hasLength(1));
        expect(calls, isNot(contains('pushToggle')));
        expect(
          find.textContaining(manager ? 'تنبيه تجريبي' : 'صامتة'),
          findsOneWidget,
        );
        await t.tap(find.text('إعدادات صوت الإشعارات'));
        await t.pumpAndSettle();
        expect(calls, contains('notificationSettings'));
      },
    );
  }
}
