import 'dart:io';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:design_system/design_system.dart' hide find;

class Fixture implements Transport {
  Fixture(this.snapshot);
  final RowData snapshot;
  @override
  Future<RowData> send(RowData q) async => q['action'] == 'login'
      ? {'token': 'test', 'username': snapshot['username']}
      : snapshot;
}

void visual(bool manager, Widget Function(Session) app) {
  final role = manager ? 'manager' : 'worker';
  testWidgets('Arabic $role screens and large text', (t) async {
    final r = await t.runAsync(
      () => Process.run('node', ['../../integration_test/fixture.mjs', role]),
    );
    expect(r!.exitCode, 0, reason: r.stderr);
    final fixture = Fixture(jsonDecode(r.stdout));
    final s = Session(manager, api: fixture);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    final fonts = FontLoader('packages/design_system/Plex');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      fonts.addFont(
        rootBundle.load(
          'packages/design_system/assets/fonts/IBMPlexSansArabic-$weight.ttf',
        ),
      );
    }
    await fonts.load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    for (final name in ['Regular', 'Filled']) {
      await (FontLoader(
            'packages/fluentui_system_icons/FluentSystemIcons-$name',
          )..addFont(
            rootBundle.load(
              'packages/fluentui_system_icons/fonts/FluentSystemIcons-$name.ttf',
            ),
          ))
          .load();
    }
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(key: key, child: app(s)));
    Future<void> shot(String name) async {
      await t.pumpAndSettle();
      await t.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 160));
      });
      await t.pump();
      await t.pumpAndSettle();
      // Check the rendered screen in memory at every size without publishing
      // screenshots of financial or worker information to the repository.
      expect(t.takeException(), isNull, reason: '$role/$name');
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      expect(boundary.size.width, greaterThan(0), reason: name);
      expect(boundary.size.height, greaterThan(0), reason: name);
      expect(boundary.debugNeedsPaint, isFalse, reason: name);
    }

    Future<void> tap(String text) async {
      await t.tap(find.text(text).hitTestable().first);
      await t.pumpAndSettle();
    }

    await shot('login');
    await tap(manager ? 'المدير' : 'ماهر');
    await tap('تسجيل الدخول');
    s.updated = '2026-12-19 18:00';
    s.toggle();
    s.toggle();
    expect(find.text('الرئيسية'), findsOneWidget);
    expect(
      t.getCenter(find.text('الرئيسية')).dx,
      greaterThan(t.getCenter(find.text('المزيد')).dx),
    );
    await shot('home');
    for (final width in [320, 360, 430, 800]) {
      t.view.physicalSize = Size(width.toDouble(), 844);
      await shot('home-$width');
    }
    t.view.physicalSize = const Size(320, 844);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    await shot('large');
    t.platformDispatcher.clearTextScaleFactorTestValue();
    t.view.physicalSize = const Size(390, 844);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip(manager ? 'إضافة حركة' : 'إجراءات حسابي'));
    await shot('actions');
    if (manager) {
      await tap('تسجيل شغل');
      await shot('work');
      await t.tap(find.byTooltip('زيادة الأساسات'));
      await t.pumpAndSettle();
      expect(find.textContaining('يصبح 8'), findsOneWidget);
      await t.tap(find.byTooltip('إغلاق'));
      await t.pumpAndSettle();
      await tap('تأكيد');
      await tap('العمال');
      await shot('team');
      expect(find.text('سجل الأسبوع'), findsNothing);
      expect(find.text('إضافة عامل'), findsNothing);
      expect(find.text('هذا الأسبوع'), findsNothing);
      expect(find.byIcon(Icons.search_rounded), findsOneWidget);
      await t.tap(
        find
            .text(s.workers.firstWhere((w) => w['archived'] != true)['name'])
            .first,
      );
      await shot('worker-profile');
      expect(find.text('تسجيل يومية'), findsOneWidget);
      expect(find.text('أجور الفترة'), findsNothing);
      expect(find.text('الإعدادات'), findsNothing);
      await t.tap(find.byTooltip('إعدادات العامل'));
      await shot('worker-settings');
      expect(find.text('دخول تطبيق العامل'), findsOneWidget);
      await t.tap(find.byTooltip('رجوع'));
      await t.pumpAndSettle();
      await tap('تسجيل يومية');
      await t.pumpAndSettle();
      await t.tap(find.text('كامل').hitTestable().first);
      await t.pumpAndSettle();
      await tap('حفظ');
      await shot('confirm-day');
      await tap('تأكيد');
      expect(find.text('اليوميات المحفوظة'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.byTooltip('إعدادات العامل'), findsOneWidget);
      await t.tap(find.byTooltip('رجوع'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('إضافة حركة'));
      await t.pumpAndSettle();
      await tap('يوميات العمال');
      await shot('attendance');
      expect(find.text('تاريخ اليومية'), findsOneWidget);
      expect(find.text('موقع العمل • اختياري'), findsNothing);
      expect(find.text('كامل').hitTestable(), findsWidgets);
      expect(find.text('نصف').hitTestable(), findsWidgets);
      await t.tap(find.byTooltip('إغلاق'));
      await t.pumpAndSettle();

      await tap('المالية');
      await shot('money');
    } else {
      expect(find.text('إجازاتي'), findsNothing);
      await t.tap(find.byTooltip('إغلاق').hitTestable().first);
      await t.pumpAndSettle();
      await tap('المزيد');
      await shot('account');
      await tap('أموالي');
      await shot('statement');
      await tap('يومياتي');
      await shot('week');
      s.offline = true;
      await tap('شهري');
      await shot('offline-month');
      expect(find.text('من اليوميات المحفوظة على الهاتف'), findsOneWidget);
      expect(find.text('التفاصيل'), findsWidgets);
    }
    await t.pumpWidget(const SizedBox());
  });
}
