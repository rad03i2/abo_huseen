import 'package:design_system/design_system.dart' hide find;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  inboxTests();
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

class _Inbox implements Transport {
  final calls = <RowData>[];
  @override
  Future<RowData> send(RowData q) async {
    calls.add(q);
    final read = calls.any((c) => c['action'] == 'commRead');
    return {
      'username': 'test',
      'project': 'p',
      'unread': read ? 0 : 1,
      'chatUnread': 1,
      'notices': [
        {
          'kind': 'chat',
          'seq': 42,
          'title': 'محادثة خاصة',
          'created': '2026-12-27T07:00:00Z',
          'body': 'رسالة',
        },
        {
          'kind': 'request',
          'worker': 'a',
          'seq': 40,
          'title': 'طلب من فارس',
          'created': '2026-12-27T06:00:00Z',
          'body': 'طلب تجريبي',
          'read': read,
        },
      ],
    };
  }
}

void inboxTests() {
  for (final manager in [true, false]) {
    testWidgets(
      'Read non-chat items automatically with separate counts ($manager)',
      (t) async {
        if (demo) return;
        final api = _Inbox();
        final session = Session(manager, api: api);
        addTearDown(session.dispose);
        session.auth = {'username': 'test'};
        session.data = {
          'today': '2026-12-27',
          'project': {'id': 'p', 'name': 'موقع تجريبي'},
          'workers': [
            {'id': 'a', 'name': 'فارس', 'code': 'W1001'},
          ],
        };
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(builder: (c) => header(c, session, 'اختبار')),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.byIcon(Icons.north_rounded), findsOneWidget);
        expect(find.textContaining('27/12'), findsOneWidget);
        await t.tap(find.byTooltip('الإشعارات'));
        await t.pumpAndSettle();
        expect(find.text('طلب من فارس'), findsOneWidget);
        expect(find.text('محادثة خاصة'), findsNothing);
        expect(find.byTooltip('تعليم الكل كمقروء'), findsNothing);
        expect(find.byTooltip('تحديث'), findsNothing);
        expect(
          api.calls.where((c) => c['action'] == 'commRead').single['args'],
          {'through': 40, 'splitInbox': true},
        );
        expect(session.unread, 0);
        expect(session.chatUnread, 1);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
