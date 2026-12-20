import 'dart:async';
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
  RowData get w => s.workers.first;
  RowData get homeWorker => rows(s.homeData['workers']).firstOrNull ?? w;
  int tab = 0, filter = 0, cashTab = 3;
  bool monthly = false;
  bool enabled(String k) => k!='leave' && s.project['options'].contains(k);
  void go(int i) {
    setState(() => tab = i);
    if (i == 1) range(s.today);
    if (i == 0) unawaited(s.refreshHome());
  }

  void range(String d) {
    final start = monthly ? month(d) : saturday(d);
    unawaited(s.refresh(
      start: start,
      end: monthly ? shift(month(start, 1), -1) : shift(start, 6),
    ).catchError((_) { if (mounted) message(context,'تعذر تحديث اليومية، حاول مجدداً'); }));
  }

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
    if (homeWorker['day'] == null) {
      message(context, 'بعد ما تسجّلت يوميتك');
      return;
    }
    openDay(context, homeWorker['day']);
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
        'advance': 'requestAdvance',
        'correction': 'requestCorrection',
      }[type]!,
      (f) => [
        if (type == 'advance') f.input('amount', 'مبلغ السلفة', money: true),
        if (e != null) strong("${entryName(e, personal: true)} • ${e['date']}"),
        f.input(
          'note',
          e == null ? 'السبب • اختياري' : 'اشرح الخطأ والتصحيح المقترح',
        ),
      ],
      (f) => {...f.v, 'entry': e?['id']},
      review: (f) =>
          "طلب ${types[type]} • ${type == 'advance' ? s.cash(f.n('amount')) : f.date}\n${f.text('note')}\nيبقى الطلب قيد المراجعة",
      save: 'مراجعة وإرسال',
    );
  }

  void quick() => menu(context, 'إجراءات حسابي', [
    ('كشف حسابي', 'clipboard', 'تفاصيل الرصيد والحركات', () => go(3)),
    ('تفاصيل اليوم', 'alarm_clock', 'الوقت والأجر', today),
    for (final t in types.entries)
      if (enabled(t.key))
        (
          'طلب ${t.value}',
          {
            'advance': 'money_bag',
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
    final h=homeWorker;
    final int b = h['totalBalance'] ?? h['balance'];
    final d = h['day'];
    return shell(c, s, tab, go, quick, switch (tab) {
      0 => [
        header(c, s, w['name']),
        sub('آخر تحديث • ${isolate(s.updated)}'),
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
            ('أجر اليوم', d?['amount'] ?? 0),
            ('دفعات اليوم', h['todayPayments'] ?? rows(h['history']).where((e)=>e['date']==s.today&&e['kind']=='payment').fold<int>(0,(a,e)=>a-(e['amount'] as int))),
          ],
          'تفاصيل حسابي',
          () => go(3),
          total:true,avatar:workerAvatar(h,48),
          hint: h['pending'] > 0 ? 'الأجر غير مكتمل • بانتظار التسعير' : null,
        ),
        gap,
        panel([
          section('دوامي اليوم', image: 'alarm_clock'),
          if (d == null) ...[
            strong('بعد ما تسجّلت يوميتك'),
            sub('تظهر هنا بعد تسجيل المدير لها.'),
          ] else ...[
            strong(dayState(d['state'])),
            if (d['minutes'] > 0)
              sub(
                "عادي ${clock(d['minutes'])} • إضافي ${clock(d['overtime'])}",
              ),
            strong(d['pending'] ? 'غير مسعّر' : s.cash(d['amount'])),
            link('تفاصيل اليوم', today),
          ],
        ]),
        section('آخر الحركات', action: link('السجل الكامل', () => go(3))),
        for (final e in rows(h['history']).take(3))
          movement(c, s, e, tap: () => openDay(c, e)),
      ],
      1 => calendar(c),
      3 => [
        title('أموالي'),
        periods(c, s),
        choices(
          ['أجوري', 'ما استلمته', 'ما أعدته', 'الكل'],
          cashTab,
          (i) => setState(() => cashTab = i),
        ),
        gap,
        ...statement(c, s, w, filter: cashTab, tap: (e) => openDay(c, e)),
      ],
      _ => [
        title('المزيد'),
        panel([workerIdentity(w),small,sub(s.project['name'])]),
        section('طلباتي', image: 'clipboard'),
        if (rows(s.data['requests']).where((r)=>r['type']!='leave').isEmpty) sub('لا توجد طلبات'),
        for (final r in rows(s.data['requests']).where((r)=>r['type']!='leave')) ...[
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
        if(!demo) panel([
          section('الإشعارات',image:'alarm_clock'),
          sub('شغّل المتابعة بالخلفية حتى يصلك تحديث حسابك عند توفر الإنترنت. قد يوقف Android المتابعة حسب البطارية.'),
          button('تشغيل متابعة الإشعارات',() async {
            try {await runtime.invokeMethod<void>('enableLiveSync');if(c.mounted)message(c,'تم طلب تشغيل المتابعة • راجع إشعار النظام');}
            catch(_){if(c.mounted)message(c,'راجع إذن الإشعارات وحاول مجدداً');}
          }),
          link('إيقاف المتابعة المستمرة',() async {try{await runtime.invokeMethod<void>('stopLiveSync');if(c.mounted)message(c,'تم إيقاف المتابعة المستمرة');}catch(_){if(c.mounted)message(c,'تعذر إيقاف المتابعة، حاول مجدداً');}}),
        ]),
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
        ['الكل', 'حضور', 'إضافي', 'غياب', 'غير مسجّل'],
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
              e?['state'] == 'غياب',
              e == null,
            ][filter])
              return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: panel([
                strong(dailyDate(day)),
                if (e != null)
                  movement(c, s, e, tap: () => openDay(c, e), showDate:false)
                else
                  sub('غير مسجّل'),
              ]),
            );
          },
        ),
    ];
  }
}
