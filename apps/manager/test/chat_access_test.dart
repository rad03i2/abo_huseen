import 'package:design_system/design_system.dart' hide find;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class RoomApi implements Transport {
  final calls = <RowData>[];
  @override
  Future<RowData> send(RowData q) async {
    calls.add(q);
    if (q['action'] == 'chatNames')
      return {
        'names': ['فارس'],
      };
    return {
      'username': 'test',
      'project': 'p',
      'memberCount': 3,
      'canStart': q['action'].toString().startsWith('staff'),
      'unread': 0,
      'chatUnread': 0,
      'notices': <RowData>[],
      'messages': <RowData>[
        {
          'seq': 7,
          'message': 'أهلًا بالفريق',
          'name': 'سالم',
          'manager': true,
          'mine': false,
          'created': '2026-12-27T07:30:00Z',
        },
      ],
    };
  }
}

void main() {
  test('Manager credentials have a separate single-use link', () {
    final code = 'f2' * 24;
    final line = invitationText('اسم', {
      'code': code,
      'username': 'lead',
      'password': 'dummy',
    }, manager: true).split('\n').last;
    expect(managerCode(line), code);
    expect(workerCode(line), isNull);
    expect(managerCode('$workerEntry$code'), isNull);
  });
  if (demo) return;
  for (final staff in [false, true]) {
    testWidgets(
      'Compact chat, reactions, swipe, named mentions and scoped send staff=$staff',
      (t) async {
        t.view.physicalSize = const Size(340, 670);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final api = RoomApi();
        final s = Session(staff, api: api)
          ..auth = {'username': 'test'}
          ..data = {
            'today': '2026-12-27',
            'project': {'id': 'p', 'name': 'موقع تجريبي'},
          };
        addTearDown(s.dispose);
        await t.pumpWidget(
          MaterialApp(
            theme: theme(),
            home: Scaffold(
              body: Builder(
                builder: (c) => TextButton(
                  onPressed: () => openCommunication(c, s, true, staff: staff),
                  child: const Text('افتح'),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('افتح'));
        await t.pumpAndSettle();
        expect(find.byTooltip('الأعضاء'), findsNothing);
        expect(
          find.byTooltip('مكالمة صوتية جماعية'),
          staff ? findsOneWidget : findsNothing,
        );
        expect(find.textContaining('2026-12-27'), findsNothing);
        final msg = find.text('أهلًا بالفريق');
        await t.tap(msg);
        await t.pumpAndSettle();
        expect(find.textContaining('2026-12-27'), findsOneWidget);
        await t.longPress(msg);
        await t.pumpAndSettle();
        await t.tap(find.text('❤️'));
        await t.pumpAndSettle();
        expect(
          api.calls.any(
            (q) => q['action'] == (staff ? 'staffReact' : 'chatReact'),
          ),
          isTrue,
        );
        await t.drag(msg, const Offset(160, 0));
        await t.pumpAndSettle();
        expect(msg, findsNWidgets(2));
        await t.enterText(find.byType(TextField), 'هلا @ف');
        await t.pump(const Duration(milliseconds: 380));
        await t.pumpAndSettle();
        if (!staff) {
          await t.tap(find.text('@فارس'));
          await t.pumpAndSettle();
        }
        await t.tap(find.byTooltip('إرسال الرسالة'));
        await t.pumpAndSettle();
        final sent = api.calls.singleWhere(
          (q) => q['action'] == (staff ? 'staffSend' : 'chatSend'),
        )['args'];
        expect(sent['reply'], 7);
        if (!staff) expect(sent['mentions'], ['فارس']);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
