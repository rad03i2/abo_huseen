import 'dart:convert';
import 'dart:io';
import 'package:design_system/design_system.dart' hide find;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manager/main.dart' as product;

void main() {
  testWidgets(
    'Worker ledger and site quantities stay legible at narrow widths',
    (t) async {
      final result = await t.runAsync(
        () => Process.run('node', [
          '../../integration_test/fixture.mjs',
          'manager',
        ]),
      );
      expect(result!.exitCode, 0);
      final s = Session(true)
        ..data = jsonDecode(result.stdout)
        ..auth = {'token': 'test'};
      final worker = s.workers.firstWhere((w) => w['day'] != null);
      final stage = rows(s.data['categories']).first;
      stage.addAll({
        'qty': 8,
        'full': 2,
        'partial': 1,
        'unknown': 1,
        'amount': 700000,
        'allocated': 250000,
        'remaining': 450000,
      });
      stage['recent']['qty'] = 5;
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 900);
      await t.pumpWidget(product.app(s));
      await t.pumpAndSettle();
      BuildContext root() => t.element(find.byType(product.Manager).first);
      product.jobs(root(), s, 0);
      await t.pumpAndSettle();
      for (final label in [
        'السابق',
        'الجديد',
        'الإجمالي',
        'مدفوع بالكامل',
        'مدفوع جزئياً',
        'غير مدفوع',
        'بانتظار التسعير',
      ]) {
        expect(find.text(label), findsWidgets);
      }
      expect(find.text('4'), findsWidgets);
      expect(find.text(s.cash(450000)), findsWidgets);
      s.toggle();
      await t.pumpAndSettle();
      expect(find.textContaining('450,000'), findsNothing);
      s.toggle();
      await t.pumpAndSettle();
      Future<void> narrow() async {
        t.view.physicalSize = const Size(320, 950);
        t.platformDispatcher.textScaleFactorTestValue = 1.8;
        await t.pumpAndSettle();
        await t.drag(find.byType(ListView).last, const Offset(0, -630));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        t.platformDispatcher.clearTextScaleFactorTestValue();
        t.view.physicalSize = const Size(390, 900);
        await t.pumpAndSettle();
      }

      await narrow();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      for (final i in [0, 1, 2]) {
        product.profile(root(), s, worker['id'], i);
        await t.pumpAndSettle();
        expect(
          find.text(['أيام الحضور', 'ملخص الحساب', 'دخول تطبيق العامل'][i]),
          findsWidgets,
        );
        await narrow();
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }
      await t.pumpWidget(const SizedBox());
    },
  );
}
