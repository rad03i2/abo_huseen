import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:design_system/design_system.dart' hide find;
import 'dart:convert';

final testCode = 'b2' * 24;

class FakeTransport implements Transport {
  @override
  Future<RowData> send(RowData q) async {
    expect(q['action'], 'workerInvite');
    expect(q['args']['worker'], 'worker');
    expect(q['project'], 'site');
    return {
      'username': 'test',
      'code': testCode,
      if (q['args']['qr'] == false) 'password': 'fake-example',
    };
  }
}

void main() {
  test('APK caption has credentials and one clickable worker link', () {
    final caption = invitationText('عامل', {
      'username': 'worker-test',
      'password': 'fake-example',
      'code': testCode,
    }, attach: true);
    expect(caption, contains('worker-test'));
    expect(caption, contains('fake-example'));
    expect(
      caption.split('\n').where((x) => x.startsWith('https://')).single,
      '$workerEntry$testCode',
    );
    expect(caption, isNot(contains('انسخ')));
    expect(caption, isNot(contains('github.com')));
  });
  testWidgets('A legacy account requires explicit consent before any change', (
    t,
  ) async {
    final s = Session(true, api: FakeTransport());
    addTearDown(s.dispose);
    s.data = {
      'project': {'id': 'site'},
    };
    await t.pumpWidget(
      MaterialApp(
        theme: theme(),
        home: Scaffold(
          body: Builder(
            builder: (c) => Column(
              children: accessControls(c, s, {
                'id': 'worker',
                'username': 'test',
                'name': 'عامل',
                'shareable': false,
              }, worker: true),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('تجهيز الباركود والمشاركة'));
    await t.pumpAndSettle();
    expect(find.textContaining('كلمة المرور الحالية'), findsOneWidget);
    await t.tap(find.text('إلغاء'));
    await t.pumpAndSettle();
    expect(find.text('تجهيز الباركود والمشاركة'), findsOneWidget);
  });
  for (final qr in [false, true]) {
    testWidgets('Manager sends a single ${qr ? "PNG" : "text"} intent', (
      t,
    ) async {
      t.view.physicalSize = const Size(360, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = Session(true, api: FakeTransport());
      addTearDown(s.dispose);
      s.data = {
        'project': {'id': 'site'},
      };
      final calls = <Map>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(runtime, (
        call,
      ) async {
        if (call.method == 'shareLogin') calls.add(call.arguments as Map);
        if (call.method == 'invitePng') {
          expect(call.arguments, '$workerEntry$testCode');
          return base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          );
        }
        return null;
      });
      await t.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(
            body: Builder(
              builder: (c) => Column(
                children: accessControls(c, s, {
                  'id': 'worker',
                  'username': 'test',
                  'name': 'عامل',
                  'shareable': true,
                }, worker: true),
              ),
            ),
          ),
        ),
      );
      await t.tap(
        find.text(qr ? 'عرض باركود الدخول' : 'مشاركة معلومات الدخول'),
      );
      await t.pumpAndSettle();
      if (!qr) {
        expect(find.text('مشاركة مع تطبيق العامل'), findsOneWidget);
        expect(find.textContaining('نسخ الشرح'), findsNothing);
      }
      final target = find.text(
        qr ? 'مشاركة صورة الباركود' : 'البيانات ورابطا الدخول والتنزيل',
      );
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
      expect(calls.length, 1);
      final args = calls.single;
      expect(args['text'], contains('$workerEntry$testCode'));
      if (qr) {
        expect(args['png'], isNotNull);
        expect(args['text'], isNot(contains('fake-example')));
      } else {
        expect(args['attach'], false);
        expect(args.containsKey('copyCaption'), isFalse);
        expect(args['text'], contains('fake-example'));
        expect(args['text'], contains('/sijil-worker.apk'));
      }
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
