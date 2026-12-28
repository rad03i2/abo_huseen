import 'package:design_system/design_system.dart' hide find;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final code = 'a3' * 24;
  test('Only the worker link and the app redirect can carry an invite', () {
    expect(workerCode('$workerEntry$code'), code);
    expect(workerCode('sijil-worker://login/#$code'), code);
    for (final invalid in [
      'https://example.invalid/#$code',
      '$workerEntry${code}0',
      '$workerEntry$code?x',
      code,
      'sijil-worker://other/#$code',
    ]) {
      expect(workerCode(invalid), isNull);
    }
  });
  test('One message contains credentials, invitation without attachment', () {
    final message = invitationText('عامل', {
      'username': 'example',
      'password': 'fictional-pass',
      'code': code,
    });
    expect(message, contains('example'));
    expect(message, contains('fictional-pass'));
    expect(
      message,
      isNot(contains('releases/latest/download/sijil-worker.apk')),
    );
    expect(message, contains('$workerEntry$code'));
    expect(
      message
          .split('\n')
          .where((l) => l.startsWith('https://'))
          .any((l) => l.contains('fictional-pass')),
      isFalse,
    );
  });

  if (demo) return;
  for (final src in [
    'فتح الكاميرا',
    'اختيار صورة من الاستديو',
    'لصق رابط الدخول',
    'رابط',
  ]) {
    testWidgets('Confirm a worker invitation from $src', (t) async {
      final s = Session(false);
      addTearDown(s.dispose);
      const incoming = MethodChannel('iq.sijil/invite');
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        incoming,
        (call) async => src == 'رابط' ? '$workerEntry$code' : null,
      );
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') {
          return {'text': 'سِجلّ\n$workerEntry$code\nرسالة خاصة'};
        }
        return null;
      });
      messenger.setMockMethodCallHandler(runtime, (call) async {
        if (call.method == 'scanInvite') {
          expect(call.arguments, src == 'فتح الكاميرا' ? 'camera' : 'gallery');
          return '$workerEntry$code';
        }
        return null;
      });
      await t.pumpWidget(MaterialApp(theme: theme(), home: Login(s)));
      await t.pumpAndSettle();
      if (src != 'رابط') {
        final button = find.text('تسجيل الدخول بالباركود');
        await t.ensureVisible(button);
        await t.tap(button);
        await t.pumpAndSettle();
        expect(find.text('لصق رابط الدخول'), findsOneWidget);
        await t.tap(find.text(src));
        await t.pumpAndSettle();
      }
      expect(find.text('دخول سريع للعامل'), findsOneWidget);
      expect(s.active, isFalse);
      await t.tap(find.text('إلغاء'));
      await t.pumpAndSettle();
      expect(s.active, isFalse);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
