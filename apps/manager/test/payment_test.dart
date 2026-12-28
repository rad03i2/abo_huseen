import 'package:manager/main.dart' as app;
import 'package:design_system/design_system.dart' hide find;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class ApiDouble implements Transport {
  final payments = <RowData>[];
  @override
  Future<RowData> send(RowData cmd) async {
    if (cmd['action'] == 'postWorkerPayment') payments.add(cmd);
    return {
      'version': 1,
      'project': {'id': 'p', 'name': 'اختبار', 'currency': 'د.ع'},
    };
  }
}

void main() {
  test('group Arabic and Latin dinars without changing the amount', () {
    for (final pair in [
      ('٢٥٠', '250'),
      ('1000', '1,000'),
      ('10000', '10,000'),
      ('100000', '100,000'),
      ('١٬٢٣٤٬٥٦٧', '1,234,567'),
    ]) {
      expect(
        const app.MoneyInput()
            .formatEditUpdate(
              TextEditingValue.empty,
              TextEditingValue(text: pair.$1),
            )
            .text,
        pair.$2,
      );
    }
  });
  for (final advance in [false, true]) {
    testWidgets(
      'silent confirmation, worker photo and payment method • advance $advance',
      (t) async {
        t.view.physicalSize = const Size(375, 812);
        t.view.devicePixelRatio = 1;
        final api = ApiDouble(), s = Session(true, api: api);
        addTearDown(s.dispose);
        s.auth = {'username': 'test'};
        s.data = {
          'version': 1,
          'project': {'id': 'p', 'currency': 'د.ع', 'name': 'اختبار'},
          'workers': [
            {'id': 'w', 'name': 'كريم', 'code': 'W1002'},
            {'id': 'a', 'name': 'زيد', 'code': 'W1003'},
          ],
        };
        await t.pumpWidget(
          MaterialApp(
            theme: theme(),
            home: Scaffold(
              body: Builder(
                builder: (c) => button(
                  'افتح',
                  () => app.payment(c, s, worker: 'a', advance: advance),
                ),
              ),
            ),
          ),
        );
        Future<void> tap(String name) async {
          await t.tap(find.text(name).hitTestable().last);
          await t.pumpAndSettle();
        }

        await tap('افتح');
        expect(find.text('زيد'), findsOneWidget);
        expect(find.textContaining('W1003'), findsNothing);
        expect(
          find.text('المرجع • اختياري'),
          advance ? findsOneWidget : findsNothing,
        );
        await tap('زيد');
        expect(find.textContaining('W1002'), findsNothing);
        await tap('كريم');
        if (advance) await tap('ماستر');
        await t.enterText(
          find.byKey(const ValueKey('payment-amount')),
          '12500',
        );
        await t.pumpAndSettle();
        expect(find.text('12,500 دينار عراقي'), findsOneWidget);
        final submit = advance ? 'حفظ' : 'دفع';
        await tap(submit);
        expect(find.text('كريم'), findsWidgets);
        await tap('إلغاء');
        expect(api.payments, isEmpty);
        await tap(submit);
        await tap('تأكيد');
        expect(t.testTextInput.isVisible, isFalse);
        expect(find.byType(SnackBar), findsNothing);
        final args = api.payments.single['args'];
        expect(args['amount'], 12500);
        expect(args['worker'], 'w');
        expect(args['method'], advance ? 'ماستر' : 'كاش');
        expect(args['type'], advance ? 'سلفة' : 'أجر');
      },
    );
  }
}
