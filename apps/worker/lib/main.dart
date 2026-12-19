import 'package:flutter/material.dart';
import 'package:design_system/design_system.dart';

void main() => runApp(app(Session(false)));
Widget app(Session s) =>
    Sijil(s, (c) => WorkerHome(s, key: ValueKey(s.project['id'])));

class WorkerHome extends StatefulWidget {
  const WorkerHome(this.s, {super.key});
  final Session s;
  @override
  State<WorkerHome> createState() => _WorkerHome();
}

class _WorkerHome extends State<WorkerHome> {
  Session get s => widget.s;
  RowData get w => s.workers.single;
  int tab = 0, filter = 0, cashTab = 3;
  bool monthly = false;
  bool enabled(String k) => s.project['options'].contains(k);
  void go(int i) {
    setState(() => tab = i);
    if (i == 1) range(s.today);
  }

  void range(String d) {
    final start = monthly ? month(d) : saturday(d);
    s.refresh(
      start: start,
      end: monthly ? shift(month(start, 1), -1) : shift(start, 6),
    );
  }

  void openLeave() => page(
    context,
    'إجازاتي',
    (c, _) => [
      periods(c, s),
      leaveList(c, s, w),
      if (enabled('leave')) button('طلب إجازة', () => request('leave')),
    ],
    session: s,
  );
  void openDay(BuildContext c, RowData e) => details(
    c,
    s,
    e,
    extras: [
      if (enabled('correction'))
        button('طلب تصحيح', () => request('correction', e), outline: true),
    ],
  );
  void today() {
    if (w['day'] == null) {
      message(context, 'بعد ما تسجّلت يوميتك');
      return;
    }
    openDay(context, w['day']);
  }

  void request(String type, [RowData? e]) {
    if (type == 'correction' && e == null) {
      final list = rows(w['history']);
      if (list.isEmpty) {
        message(context, 'اختر فترة فيها حركة لتصحيحها');
        return;
      }
      menu(context, 'اختر الحركة', [
        for (final a in list)
          (
            entryName(a, personal: true),
            'receipt',
            a['date'] as String,
            () => request(type, a),
          ),
      ]);
      return;
    }
    edit(
      context,
      s,
      'طلب ${types[type]}',
      {
        'leave': 'requestLeave',
        'advance': 'requestAdvance',
        'correction': 'requestCorrection',
      }[type]!,
      (f) => [
        if (type == 'advance') f.input('amount', 'مبلغ السلفة', money: true),
        if (type == 'leave') ...[
          f.day('date', 'أول يوم'),
          f.day('end', 'آخر يوم'),
          f.toggle('paid', 'مدفوعة'),
        ],
        if (e != null) strong("${entryName(e, personal: true)} • ${e['date']}"),
        f.input(
          'note',
          e == null ? 'السبب • اختياري' : 'اشرح الخطأ والتصحيح المقترح',
        ),
      ],
      (f) => {...f.v, 'entry': e?['id']},
      initial: {'end': s.today},
      review: (f) =>
          "طلب ${types[type]} • ${type == 'advance' ? s.cash(f.n('amount')) : f.date} ${type == 'leave' ? f.text('end') : ''}\n${f.text('note')}\nيبقى الطلب قيد المراجعة",
      save: 'مراجعة وإرسال',
    );
  }

  void quick() => menu(context, 'إجراءات حسابي', [
    ('كشف حسابي', 'clipboard', 'تفاصيل الرصيد والحركات', () => go(3)),
    ('إجازاتي', 'beach_with_umbrella', 'المدفوعة وغير المدفوعة', openLeave),
    ('تفاصيل اليوم', 'alarm_clock', 'الوقت والأجر', today),
    for (final t in types.entries)
      if (enabled(t.key))
        (
          'طلب ${t.value}',
          {
            'advance': 'money_bag',
            'leave': 'spiral_calendar',
            'correction': 'receipt',
          }[t.key]!,
          'للمراجعة من المدير',
          () => request(t.key),
        ),
  ]);
  @override
  Widget build(BuildContext c) {
    if (s.workers.isEmpty)
      return Scaffold(body: SafeArea(child: button('تسجيل الخروج', s.logout)));
    final int b = w['balance'];
    final d = w['day'];
    return shell(c, s, tab, go, quick, switch (tab) {
      0 => [
        header(c, s, w['name']),
        sub('آخر تحديث • ${isolate(s.updated)}'),
        periods(c, s),
        small,
        hero(
          s,
          b > 0
              ? 'باقي إلك'
              : b < 0
              ? 'سلفة عليك'
              : 'حسابك متوازن',
          'money_bag',
          b,
          [
            ('استحقاقي', w['earned']),
            ('استلمت', w['received']),
            ('رجّعت', w['returned']),
          ],
          'شلون انحسب؟',
          () => go(3),
          hint: w['pending'] > 0 ? 'الأجر غير مكتمل • بانتظار التسعير' : null,
        ),
        gap,
        panel([
          section('دوامي اليوم', image: 'alarm_clock'),
          if (d == null) ...[
            strong('بعد ما تسجّلت يوميتك'),
            sub('تظهر هنا بعد تسجيل المدير لها.'),
          ] else ...[
            strong(d['state']),
            if (d['location'].isNotEmpty) sub(d['location']),
            if (d['minutes'] > 0)
              sub(
                "عادي ${clock(d['minutes'])} • إضافي ${clock(d['overtime'])}",
              ),
            strong(d['pending'] ? 'غير مسعّر' : s.cash(d['amount'])),
            link('تفاصيل اليوم', today),
          ],
        ]),
        tile(
          'إجازاتي',
          openLeave,
          image: 'beach_with_umbrella',
          detail:
              rows(w['upcoming']).firstOrNull?['date'] ?? 'لا توجد إجازة مقبلة',
        ),
        section('آخر الحركات', action: link('السجل الكامل', () => go(3))),
        for (final e in rows(w['history']).take(3))
          movement(c, s, e, tap: () => openDay(c, e)),
      ],
      1 => calendar(c),
      3 => [
        title('أموالي'),
        periods(c, s),
        choices(
          ['استحقاقاتي', 'ما استلمته', 'ما أعدته', 'الكل'],
          cashTab,
          (i) => setState(() => cashTab = i),
        ),
        gap,
        ...statement(c, s, w, filter: cashTab, tap: (e) => openDay(c, e)),
      ],
      _ => [
        title('المزيد'),
        section("${w['name']} • ${w['code']}", image: 'identification_card'),
        tile('إجازاتي', openLeave, image: 'beach_with_umbrella'),
        section('طلباتي', image: 'clipboard'),
        if (rows(s.data['requests']).isEmpty) sub('لا توجد طلبات'),
        for (final r in rows(s.data['requests'])) ...[
          panel([
            strong("طلب ${types[r['type']]} • ${r['date']}"),
            sub(r['status'], teal),
            if (r['reply'] != null) sub(r['reply']),
            if (r['status'] == 'قيد المراجعة')
              link(
                'إلغاء الطلب',
                () => edit(
                  c,
                  s,
                  'إلغاء الطلب',
                  'cancelRequest',
                  (f) => [sub(r['date'])],
                  (f) => {'request': r['id']},
                  save: 'تأكيد الإلغاء',
                ),
              ),
          ]),
          small,
        ],
        ...account(c, s),
      ],
    });
  }

  List<Widget> calendar(BuildContext c) {
    final days = rows(w['history']).where((e) => e['kind'] == 'attendance');
    return [
      title('يومياتي'),
      choices(['أسبوعي', 'شهري'], monthly ? 1 : 0, (i) {
        setState(() => monthly = i == 1);
        range(s.today);
      }),
      pair(
        link('السابق', () => range(shift(s.from, -1))),
        link('التالي', () => range(shift(s.to, 1))),
      ),
      choices(
        ['الكل', 'حضور', 'إضافي', 'إجازة', 'غياب', 'غير مسجّل'],
        filter,
        (i) => setState(() => filter = i),
      ),
      sub("الحضور ${w['present']} • مكافئ الأيام ${w['equivalent']}"),
      gap,
      for (final day in between(s.from, s.to))
        Builder(
          builder: (x) {
            final e = days.where((r) => r['date'] == day).firstOrNull;
            if (![
              true,
              (e?['minutes'] ?? 0) > 0,
              (e?['overtime'] ?? 0) > 0,
              e?['state']?.startsWith('إجازة') == true,
              e?['state'] == 'غياب',
              e == null,
            ][filter])
              return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: panel([
                strong(pretty(day)),
                if (e != null)
                  movement(c, s, e, tap: () => openDay(c, e))
                else
                  sub('غير مسجّل'),
              ]),
            );
          },
        ),
    ];
  }
}
