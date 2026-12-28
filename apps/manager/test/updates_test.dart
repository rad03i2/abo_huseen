import 'dart:async';
import 'package:design_system/design_system.dart' hide find;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

RowData manifest(String role) => {
  'tag_name': 'v1.4.5-build12',
  'assets': [
    {
      'name': 'sijil-$role.apk',
      'size': 100,
      'digest': 'sha256:${'a' * 64}',
      'id': 77,
    },
  ],
};

void main() {
  test('select only matching, complete, newer releases', () {
    expect(parseRelease(manifest('manager'), true, 11)?.version, '1.4.5');
    expect(parseRelease(manifest('worker'), false, 12), isNull);
    expect(
      () => parseRelease(manifest('worker'), true, 11),
      throwsFormatException,
    );
    final broken = manifest('manager');
    broken['assets'][0]['digest'] = 'sha256:bad';
    expect(() => parseRelease(broken, true, 11), throwsFormatException);
    expect(
      () => parseRelease(
        {...manifest('worker'), 'tag_name': 'v1.4.5-build12/other'},
        false,
        11,
      ),
      throwsFormatException,
    );
  });
  test(
    'API outage falls back to the release manifest without trusting supplied URLs',
    () async {
      final urls = <String>[];
      final update = await findUpdate(
        false,
        current: 10,
        read: (url) async {
          urls.add(url);
          if (urls.length == 1) throw TimeoutException('test outage');
          final data = manifest('worker');
          data['assets'][0]['browser_download_url'] =
              'https://untrusted.invalid';
          return data;
        },
      );
      expect(
        urls.last,
        endsWith('/releases/latest/download/sijil-update.json'),
      );
      expect(
        update?.install['url'],
        'https://github.com/rad03i2/abo_huseen/releases/download/v1.4.5-build12/sijil-worker.apk',
      );
    },
  );
  testWidgets('untrusted signature cannot offer a browser workaround', (
    t,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(runtime, (call) async {
      if (call.method == 'installUpdate')
        throw PlatformException(code: 'signature');
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(runtime, null));
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UpdateDialog(
            lookup: () async => parseRelease(manifest('worker'), false, 11),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('تنزيل وتثبيت'));
    await t.pumpAndSettle();
    expect(find.textContaining('توقيع التحديث'), findsOneWidget);
    expect(find.text('التنزيل عبر المتصفح'), findsNothing);
  });
  for (final manager in [false, true]) {
    final role = manager ? 'manager' : 'worker';
    testWidgets(
      'More shows identity without login data and account menu $role',
      (t) async {
        final s = Session(manager);
        addTearDown(s.dispose);
        s.data = {
          'username': 'fake.test',
          'project': {'owner': 'حسن', 'name': 'مشروع'},
        };
        await t.pumpWidget(
          MaterialApp(
            theme: theme(),
            home: Scaffold(
              body: Builder(
                builder: (c) => SingleChildScrollView(
                  child: Column(
                    children: [
                      moreProfile(
                        s,
                        worker: manager
                            ? null
                            : {
                                'name': 'ماهر',
                                'code': 'W1002',
                                'specialty': 'حداد',
                              },
                      ),
                      ...account(c, s),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(
          t.getCenter(find.text(manager ? 'حسن' : 'ماهر')).dx,
          closeTo(400, 1),
        );
        for (final text in [
          'fake.test',
          'آخر تحديث',
          'GitHub',
          'تغيير كلمة المرور',
          'تسجيل الخروج',
          'المساعدة',
        ]) {
          expect(find.textContaining(text), findsNothing);
        }
        expect(find.text('تحديث التطبيق'), findsOneWidget);
        expect(find.textContaining('رضوان عبدالهادي'), findsOneWidget);
      },
    );
    testWidgets('check, confirm and download $role data without bytes', (
      t,
    ) async {
      t.view.physicalSize = const Size(320, 650);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final pending = Completer<void>();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(runtime, (call) async {
        if (call.method == 'installUpdate') {
          expect(call.arguments['url'], endsWith('/sijil-$role.apk'));
          expect(call.arguments['target'], 12);
          return pending.future;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(runtime, null));
      final query = Completer<AppRelease?>();
      await t.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: UpdateDialog(lookup: () => query.future)),
          ),
        ),
      );
      await t.pump();
      expect(find.text('جارٍ البحث عن تحديث'), findsOneWidget);
      query.complete(parseRelease(manifest(role), manager, 11));
      await t.pumpAndSettle();
      expect(find.text('يتوفر تحديث'), findsOneWidget);
      expect(find.text('1.4.5'), findsOneWidget);
      expect(find.text('إلغاء'), findsOneWidget);
      await t.tap(find.text('تنزيل وتثبيت'));
      await t.pump();
      await messenger.handlePlatformMessage(
        'iq.sijil/update_progress',
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('progress', {
            'phase': 'download',
            'done': 6312,
            'total': 10000,
          }),
        ),
        (_) {},
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      expect(find.text('63.12%'), findsOneWidget);
      expect(find.textContaining('MB'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      pending.completeError(PlatformException(code: 'network'));
      await t.pumpAndSettle();
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      expect(find.text('التنزيل عبر المتصفح'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
