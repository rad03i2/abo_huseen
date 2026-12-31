import 'package:design_system/design_system.dart' hide find;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  inboxTests();
  contactTests();
  for (final manager in [true, false]) {
    testWidgets(
      'local notification control for ${manager ? "manager" : "worker"}',
      (t) async {
        final calls = <String>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(runtime, (call) async {
          calls.add(call.method);
          if (call.method == 'callHealth') return 'آخر توقف تجريبي';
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
        final check = find.text('تشخيص توقف التطبيق');
        await t.ensureVisible(check);
        await t.pumpAndSettle();
        await t.tap(check);
        await t.pumpAndSettle();
        expect(calls.where((m) => m == 'callHealth'), hasLength(1));
        expect(find.text('آخر توقف تجريبي'), findsOneWidget);
        await t.tap(find.text('إغلاق'));
        await t.pumpAndSettle();
        expect(find.text('آخر توقف تجريبي'), findsNothing);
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
          'receiptLog': {
            'items': [
              {
                'version': 11,
                'action': 'postWorkerPayment',
                'worker': 'a',
                'date': '2026-12-27',
                'created': '2026-12-27T09:00:00Z',
                'lines': [
                  {
                    'kind': 'payment',
                    'worker': 'a',
                    'amount': -1500,
                    'method': 'كاش',
                  },
                ],
              },
            ],
          },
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
        expect(find.byIcon(Icons.send_rounded), findsOneWidget);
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
        await t.tap(find.text('سجل الحركات'));
        await t.pumpAndSettle();
        expect(find.textContaining('سند 11'), findsOneWidget);
        await t.tap(find.textContaining('سند 11'));
        await t.pumpAndSettle();
        expect(find.text('كاش'), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}

class _Contact implements Transport {
  final calls = <RowData>[];
  @override
  Future<RowData> send(RowData q) async {
    calls.add(q);
    if (q['action'] == 'directOpen') return {'direct': 'abc'};
    if (q['action'] == 'directList')
      return {
        'threads': [
          {
            'direct': 'abc',
            'name': 'مشرف الموقع',
            'role': 'مشرف',
            'message': 'نص تجريبي',
            'unread': 1,
          },
        ],
      };
    if (q['action'] == 'directCall') return {'ended': true};
    if (q['action'] == 'comm') return {};
    return {
      'name': 'مشرف الموقع',
      'messages': [
        {'seq': 5, 'message': 'نص تجريبي', 'mine': false},
      ],
    };
  }
}

void contactTests() {
  for (final manager in [true, false]) {
    testWidgets('Private path and vertical send icon for manager=$manager', (
      t,
    ) async {
      if (demo) return;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      t.view.physicalSize = const Size(338, 735);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final api = _Contact();
      final s = Session(manager, api: api)
        ..auth = {'username': 'test'}
        ..data = {
          'today': '2026-12-30',
          'project': {'id': 'p', 'name': 'المشروع'},
        };
      addTearDown(s.dispose);
      final methods = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(runtime, (
        c,
      ) async {
        if (c.method == 'phoneDial') expect(c.arguments, '+9647701234567');
        methods.add(c.method);
        return null;
      });
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          runtime,
          null,
        ),
      );
      await t.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: Builder(
                builder: (c) => Column(
                  children: [
                    header(c, s, 'اختبار'),
                    if (manager)
                      WorkerContact(s, {
                        'id': 'w',
                        'name': 'عامل',
                        'phone': '+٩٦٤ ٧٧٠١٢٣٤٥٦٧',
                      }),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      void checkArrow() {
        final box = t.widget<RotatedBox>(
          find
              .ancestor(
                of: find.byIcon(Icons.send_rounded),
                matching: find.byType(RotatedBox),
              )
              .first,
        );
        expect(box.quarterTurns, 3);
      }

      checkArrow();
      if (manager) {
        await t.tap(find.text('اتصال هاتفي'));
        await t.pumpAndSettle();
        expect(methods, contains('phoneDial'));
        await t.tap(find.text('اتصال بالتطبيق'));
        await t.pumpAndSettle();
        await t.tap(find.text('اتصال'));
        await t.pumpAndSettle();
        expect(
          api.calls.any(
            (q) => q['action'] == 'directCall' && q['args']['direct'] == 'abc',
          ),
          true,
        );
        Navigator.of(t.element(find.text("انتهت المكالمة").first)).pop();
        await t.pumpAndSettle();
        await t.tap(find.text('رسالة خاصة'));
      } else {
        await t.tap(find.byTooltip('رسائل الإدارة'));
        await t.pumpAndSettle();
        await t.tap(find.text('مشرف الموقع'));
      }
      await t.pumpAndSettle();
      expect(find.text('نص تجريبي'), findsOneWidget);
      checkArrow();
      await t.enterText(find.byType(TextField), 'اختبار خاص');
      await t.tap(find.byTooltip('إرسال الرسالة'));
      await t.pumpAndSettle();
      final sent = api.calls.singleWhere((q) => q['action'] == 'directSend');
      expect(sent['args']['direct'], 'abc');
      expect(
        api.calls.any(
          (q) => q['action'] == 'chatSend' || q['action'] == 'chatCall',
        ),
        false,
      );
      await t.pumpWidget(const SizedBox());
    });
  }
}
