import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
      'phone': '07701234567',
      'code': testCode,
      if (q['args']['qr'] == false) 'password': 'fake-example',
    };
  }
}

void main() {
  test('Login text has credentials and one clickable worker link', () {
    final caption = invitationText('عامل', {
      'username': 'worker-test',
      'password': 'fake-example',
      'code': testCode,
    });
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
                  'phone': '07701234567',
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
        expect(find.text('مشاركة تطبيق العامل'), findsOneWidget);
        expect(find.text('مشاركة بيانات الدخول'), findsOneWidget);
        expect(find.textContaining('نسخ الشرح'), findsNothing);
        expect(find.text('ملف التطبيق فقط'), findsNothing);
      }
      final target = find
          .text(qr ? 'مشاركة صورة الباركود' : 'مشاركة بيانات الدخول')
          .last;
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
        expect(args['number'], '9647701234567');
        expect((args['text'] as String).split('\n').length, 3);
        expect(args.containsKey('copyCaption'), isFalse);
        expect(args['text'], contains('fake-example'));
        expect(args['text'], isNot(contains('/sijil-worker.apk')));
      }
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final hasPhone in [true, false]) {
    testWidgets('APK only to stored number, missing number blocked $hasPhone', (
      t,
    ) async {
      final s = Session(true, api: NeverInvite());
      addTearDown(s.dispose);
      s.data = {
        'project': {'id': 'site'},
      };
      final calls = <MethodCall>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(runtime, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(runtime, null));
      var lookups = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Scaffold(
            body: Builder(
              builder: (c) => Column(
                children: accessControls(
                  c,
                  s,
                  {
                    'id': 'worker',
                    'username': 'test',
                    'name': 'عامل',
                    'phone': hasPhone ? '07701234567' : '',
                    'shareable': true,
                  },
                  worker: true,
                  releaseLookup: (manager) async {
                    expect(manager, false);
                    lookups++;
                    return const AppRelease('1.9.1', {
                      'target': 19,
                      'bytes': 100,
                      'sha': 'test',
                      'url': 'test',
                      'asset': 0,
                    });
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('مشاركة معلومات الدخول'));
      await t.pumpAndSettle();
      await t.tap(find.text('مشاركة تطبيق العامل'));
      await t.pumpAndSettle();
      if (!hasPhone) {
        expect(lookups, 0);
        expect(
          calls.where((c) => ['prepareShare', 'shareLogin'].contains(c.method)),
          isEmpty,
        );
        expect(find.textContaining('أضف رقم هاتف'), findsOneWidget);
      } else {
        expect(lookups, 1);
        expect(
          calls
              .where((c) => ['prepareShare', 'shareLogin'].contains(c.method))
              .map((r) => r.method),
          ['prepareShare', 'shareLogin'],
        );
        final file =
            calls.singleWhere((c) => c.method == 'shareLogin').arguments as Map;
        expect(file, {
          'pkg': 'iq.sijil.worker',
          'number': '9647701234567',
          'attach': true,
        });
        expect(
          calls
              .singleWhere((c) => c.method == 'prepareShare')
              .arguments['target'],
          19,
        );
      }
    });
  }
}

class NeverInvite implements Transport {
  @override
  Future<RowData> send(RowData q) async =>
      throw StateError('APK sharing must not issue an invitation');
}
