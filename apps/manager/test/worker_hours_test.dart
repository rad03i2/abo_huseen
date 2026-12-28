import 'package:design_system/design_system.dart' hide find;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manager/main.dart' as app;

class Recorder implements Transport {
  final writes = <RowData>[];
  @override
  Future<RowData> send(RowData cmd) async {
    if (['createWorker', 'settings'].contains(cmd['action'])) writes.add(cmd);
    return {
      'version': 1,
      'project': {'id': 'p', 'name': 'اختبار', 'currency': 'د.ع'},
    };
  }
}

void main() {
  test(
    'hours round-trip every valid standard minute and accept Arabic fractions',
    () {
      for (var m = 1; m <= 1440; m++) {
        expect(app.workMinutes(app.workHours(m)), m);
      }
      expect(app.workMinutes('٧٫٥'), 450);
      expect(app.workMinutes('8,25'), 495);
      for (final invalid in [
        '',
        '0',
        '0.01',
        '25',
        '-2',
        '8:30',
        'NaN',
        '8.234',
      ]) {
        expect(app.workMinutes(invalid), isNull);
      }
    },
  );

  testWidgets(
    'New worker inherits hours, groups wages and sends integer minutes',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final api = Recorder(), s = Session(true, api: api);
      addTearDown(s.dispose);
      s.auth = {'username': 'test'};
      s.data = {
        'version': 1,
        'project': {
          'id': 'p',
          'name': 'اختبار',
          'currency': 'د.ع',
          'policy': {'standard': 450, 'factor': false, 'extra': 2500},
        },
      };
      await t.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(
            body: Builder(
              builder: (c) => button('افتح', () => app.newWorker(c, s)),
            ),
          ),
        ),
      );
      await t.tap(find.text('افتح'));
      await t.pumpAndSettle();
      expect(find.text('اسم العامل'), findsOneWidget);
      expect(find.text('جلب من جهة الاتصال'), findsOneWidget);
      final hours = find.byKey(const ValueKey('work-hours'));
      final day = find.byKey(const ValueKey('money-day'));
      final extra = find.byKey(const ValueKey('money-extra'));
      expect(t.widget<TextField>(hours).controller!.text, '7.5');
      expect(t.widget<TextField>(extra).controller!.text, '2,500');
      expect(find.text('دقائق الدوام الكامل'), findsNothing);
      await t.enterText(find.byType(TextField).first, 'عامل اختبار');
      await t.ensureVisible(day);
      await t.enterText(day, '45000');
      await t.pumpAndSettle();
      expect(t.widget<TextField>(day).controller!.text, '45,000');
      expect(find.text('45,000 دينار عراقي'), findsOneWidget);
      await t.ensureVisible(hours);
      await t.enterText(hours, '٨٫٥');
      await t.pumpAndSettle();
      await t.ensureVisible(extra);
      await t.enterText(extra, '٣٠٠٠');
      await t.pumpAndSettle();
      final save = find.text('حفظ').hitTestable().last;
      await t.tap(save);
      await t.pumpAndSettle();
      expect(find.textContaining('8.5 ساعة'), findsOneWidget);
      await t.tap(find.text('تأكيد'));
      await t.pumpAndSettle();
      final args = api.writes.single['args'];
      expect(args['standard'], 510);
      expect(args['day'], 45000);
      expect(args['extra'], 3000);
    },
  );
  testWidgets('Project hours editor sends the existing protocol in minutes', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = Recorder(), s = Session(true, api: api);
    addTearDown(s.dispose);
    s.auth = {'username': 'test'};
    s.data = {
      'version': 1,
      'project': {
        'id': 'p',
        'name': 'اختبار',
        'currency': 'د.ع',
        'owner': 'مدير',
        'contractor': 'طرف',
        'label': 'المقاول',
        'options': [],
        'policy': {'standard': 480, 'extra': 2500, 'factor': false},
      },
    };
    await t.pumpWidget(
      MaterialApp(
        theme: theme(),
        home: Scaffold(
          body: Builder(
            builder: (c) => button('افتح', () => app.setup(c, s, update: true)),
          ),
        ),
      ),
    );
    await t.tap(find.text('افتح'));
    await t.pumpAndSettle();
    final hours = find.byKey(const ValueKey('work-hours'));
    await t.ensureVisible(hours);
    expect(t.widget<TextField>(hours).controller!.text, '8');
    await t.enterText(hours, '7.5');
    await t.pumpAndSettle();
    await t.tap(find.text('حفظ').hitTestable().last);
    await t.pumpAndSettle();
    expect(find.textContaining('7.5 ساعة'), findsOneWidget);
    await t.tap(find.text('تأكيد'));
    await t.pumpAndSettle();
    expect(api.writes.single['args']['standard'], 450);
  });
}
