import "package:flutter/services.dart";
import 'package:flutter/material.dart';
import 'package:design_system/design_system.dart';
part 'work.dart';
part 'team.dart';
part 'finance.dart';
part 'payment.dart';
part 'settings.dart';

void main() => runApp(app(Session(true)));
Widget app(Session s) =>
    Sijil(s, (c) => Manager(s, key: ValueKey(s.project['id'])));

class Manager extends StatefulWidget {
  const Manager(this.s, {super.key});
  final Session s;
  @override
  State<Manager> createState() => _Manager();
}

class _Manager extends State<Manager> {
  Session get s => widget.s;
  int tab = 0, filter = 0, finance = 0;
  final search = TextEditingController(), query = TextEditingController();
  @override
  void dispose() {
    search.dispose();
    query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    if (s.project.isEmpty)
      return Scaffold(
        body: SafeArea(
          child: scroll(c, [
            title('مرحباً بك في سِجلّ'),
            gap,
            panel([
              art('building_construction', 72),
              strong('ابدأ بتعريف موقع العمل الأول'),
              gap,
              button('إنشاء موقع عمل', () => setup(c, s)),
              if (!demo) photoControl(c, s),
            ]),
          ]),
        ),
      );
    return shell(
      c,
      s,
      tab,
      (i) => setState(() => tab = i),
      () => quick(c, s),
      switch (tab) {
        1 => teamPage(
          c,
          s,
          filter,
          search,
          (x) => setState(() => filter = x),
          () => setState(() {}),
        ),
        3 => moneyPage(
          c,
          s,
          finance,
          (x) => setState(() => finance = x),
          query,
          () => setState(() {}),
        ),
        4 => more(c, s),
        _ => home(c, s, () => setState(() => tab = 3)),
      },
    );
  }
}

List<RowData> active(Session s) =>
    s.workers.where((w) => w['archived'] != true).toList();
List<Widget> home(BuildContext c, Session s, VoidCallback finance) {
  final all = active(s);
  RowData? day(RowData w) => s.savedDay(w['id'], s.today) ?? w['day'];
  final missing = all.where((w) => day(w) == null).length;
  final absent = all.where((w) => day(w)?['state'] == 'غياب').length;
  return [
    header(c, s, s.project['owner'], createProject: () => setup(c, s)),
    periods(c, s),
    small,
    contractHero(c, s),
    if (missing > 0)
      link(
        'باقي $missing بدون تسجيل اليوم  •  أكمل اليوميات',
        () => attendance(c, s),
      ),
    section(
      'شغل الموقع',
      image: 'building_construction',
      action: link('تسجيل شغل', () => work(c, s)),
    ),
    ...categories(c, s, true),
    button('كل أعمال الموقع', () => jobs(c, s), outline: true),
    gap,
    panel([
      section('دوام اليوم', image: 'alarm_clock'),
      quantityStrip([
        ('حضور', all.length - missing - absent, teal),
        ('غياب', absent, red),
        ('غير مسجّل', missing, bronze),
      ]),
      gap,
      button(
        all.isEmpty ? 'أضف أول عامل' : 'أكمل اليوميات',
        () => all.isEmpty ? newWorker(c, s) : attendance(c, s),
        outline: true,
      ),
    ]),
    gap,
    payroll(s),
    panel([
      section('حساب الشهر', image: 'clipboard'),
      button('عرض حساب الشهر', () async {
        try {
          await s.refresh(start: month(s.today), end: s.today);
          if (c.mounted) report(c, s);
        } catch (_) {
          if (c.mounted) message(c, 'تعذر عرض حساب الشهر، حاول مجدداً');
        }
      }, outline: true),
    ]),
    section('آخر الحركات', action: link('عرض الكل', finance)),
    for (final e in rows(s.data['recent']).take(5))
      movement(c, s, e, showName: true, tap: () => inspect(c, s, e)),
  ];
}

void quick(BuildContext c, Session s) => menu(c, 'شنو تريد تسجّل؟', [
  (
    'تسجيل شغل',
    'building_construction',
    'أضف إنجاز فقرة أو أكثر',
    () => work(c, s),
  ),
  (
    'يوميات العمال',
    'alarm_clock',
    'الحضور والساعات والإضافي',
    () => attendance(c, s),
  ),
  (
    'استلمت من ${s.project['label']}',
    'briefcase',
    'سحبة عامة أو دفعة مخصّصة',
    () => receipt(c, s),
  ),
  ('دفعت لعامل', 'money_with_wings', 'أجر أو سلفة', () => payment(c, s)),
  (
    'استرجعت من عامل',
    'receipt',
    'مبلغ رجّعه فعلاً',
    () => payment(c, s, back: true),
  ),
  (
    'إضافة عامل',
    'rescue_workers_helmet',
    'ملف وشروط الأجر',
    () => newWorker(c, s),
  ),
  (
    'المزيد من الحركات',
    'clipboard',
    'الافتتاح والتسوية والرد',
    () => menu(c, 'المزيد من الحركات', [
      ('نقل الدفتر', 'open_file_folder', 'رصيد قديم', () => opening(c, s)),
      ('تسوية بسبب', 'money_bag', 'تعديل موثّق', () => adjust(c, s)),
      (
        'رددت للمقاول',
        'briefcase',
        'مرتجع مرتبط بسند',
        () => receipt(c, s, refund: true),
      ),
    ]),
  ),
]);
