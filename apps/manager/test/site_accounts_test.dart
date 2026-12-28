import 'package:design_system/design_system.dart' hide find;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manager/main.dart' as product;

void main() {
  test('Iraqi WhatsApp numbers or manual recipient for missing numbers', () {
    for (final number in [
      '٠٧٧٠ ١٢٣ ٤٥٦٧',
      '+964 (770) 123-4567',
      '009647701234567',
      '۷۷۰۱۲۳۴۵۶۷',
    ]) {
      expect(whatsappNumber(number), '9647701234567');
    }
    expect(whatsappNumber(''), isEmpty);
    expect(whatsappNumber('0770'), isEmpty);
  });
  for (final manager in [true, false]) {
    testWidgets(
      'Project selector access and plain greeting for manager=$manager',
      (t) async {
        final s = Session(manager);
        addTearDown(s.dispose);
        s.data = {
          'display': 'أحمد',
          'project': {'name': 'موقع أ', 'id': 'a'},
          'projects': [
            {'id': 'a', 'name': 'موقع أ'},
            {'id': 'b', 'name': 'موقع ب'},
          ],
        };
        await t.pumpWidget(
          MaterialApp(
            theme: theme(),
            home: Scaffold(
              body: Builder(
                builder: (c) => header(
                  c,
                  s,
                  'حسن',
                  createProject: () => product.setup(c, s),
                ),
              ),
            ),
          ),
        );
        expect(find.text('هلا، أحمد'), findsOneWidget);
        await t.tap(find.text('هلا، أحمد'));
        await t.pumpAndSettle();
        expect(find.text('حسابي'), findsNothing);
        await t.tap(find.text('موقع أ'));
        await t.pumpAndSettle();
        expect(
          find.text('اختر المشروع'),
          manager ? findsOneWidget : findsNothing,
        );
        expect(find.text('موقع ب'), manager ? findsOneWidget : findsNothing);
        expect(
          find.text('إنشاء مشروع جديد'),
          manager ? findsOneWidget : findsNothing,
        );
        if (manager) {
          await t.tap(find.text('إنشاء مشروع جديد'));
          await t.pumpAndSettle();
          expect(find.text('اسم المجمّع'), findsOneWidget);
          expect(
            find.byWidgetPredicate(
              (w) => w is TextField && w.controller?.text == 'موقع أ',
            ),
            findsNothing,
          );
        }
      },
    );
  }
  testWidgets('Empty manager sees first site action', (t) async {
    final s = Session(true);
    addTearDown(s.dispose);
    await t.pumpWidget(MaterialApp(theme: theme(), home: product.Manager(s)));
    expect(find.text('إنشاء موقع عمل'), findsOneWidget);
    await t.tap(find.text('إنشاء موقع عمل'));
    await t.pumpAndSettle();
    expect(find.text('اسم المجمّع'), findsOneWidget);
  });
}
