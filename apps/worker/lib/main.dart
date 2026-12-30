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
  String? localDay;
  bool enabled(String k) => k != 'leave' && s.project['options'].contains(k);
  void go(int i) {
    setState(() => tab = i);
    if (i == 1) range(s.today);
    if (i == 0) unawaited(s.refreshHome());
  }

  void range(String d) {
    final start = monthly ? month(d) : saturday(d);
    if (s.offline) {
      setState(() => localDay = d);
      return;
    }
    localDay = null;
    unawaited(
      s
          .refresh(
            start: start,
            end: monthly ? shift(month(start, 1), -1) : shift(start, 6),
          )
          .catchError((_) {
            if (!mounted) return;
            if (s.offline) {
              setState(() => localDay = d);
              return;
            }
            message(context, 'تعذر تحديث اليومية، حاول مجدداً');
          }),
    );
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
      {'advance': 'requestAdvance', 'correction': 'requestCorrection'}[type]!,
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
          {'advance': 'money_bag', 'correction': 'receipt'}[t.key]!,
          'للمراجعة من المدير',
          () => request(t.key),
        ),
  ]);
  @override
  Widget build(BuildContext c) {
    if (s.workers.isEmpty)
      return Scaffold(body: SafeArea(child: button('تسجيل الخروج', s.logout)));
    final h = homeWorker;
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
            (
              'دفعات اليوم',
              h['todayPayments'] ??
                  rows(h['history'])
                      .where(
                        (e) => e['date'] == s.today && e['kind'] == 'payment',
                      )
                      .fold<int>(0, (a, e) => a - (e['amount'] as int)),
            ),
          ],
          'تفاصيل حسابي',
          () => go(3),
          total: true,
          avatar: workerAvatar(h, 48),
          hint: h['pending'] > 0 ? 'الأجر غير مكتمل • بانتظار التسعير' : null,
        ),
        gap,
        section('دوامي اليوم', image: 'alarm_clock'),
        if (d == null)
          softBox([
            strong('بعد ما تسجّلت يوميتك'),
            sub('تظهر هنا بعد تسجيل المدير لها.'),
          ], color: Colors.white)
        else
          movement(c, s, d, tap: today, showDate: true),
        section('آخر الحركات', action: link('السجل الكامل', () => go(3))),
        for (final e in rows(
          h['history'],
        ).where((r) => d == null || r['id'] != d['id']).take(3))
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
        moreProfile(s, worker: w),
        if (!demo) photoControl(c, s),
        if (!demo) ...[gap, lockTile(c, s), gap],
        section('طلباتي', image: 'clipboard'),
        if (rows(s.data['requests']).where((r) => r['type'] != 'leave').isEmpty)
          sub('لا توجد طلبات'),
        for (final r in rows(
          s.data['requests'],
        ).where((r) => r['type'] != 'leave')) ...[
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
    final anchor = localDay;
    final start = anchor == null
        ? s.from
        : (monthly ? month(anchor) : saturday(anchor));
    final end = anchor == null
        ? s.to
        : (monthly ? shift(month(start, 1), -1) : shift(start, 6));
    final saved = <String, RowData>{};
    final known = <String>{};
    final dates = between(start, end);
    // A missing row outside a cached range is unknown, not an absence.
    for (final report in [if (anchor != null) s.homeData, s.data]) {
      if (report['project']?['id'] != s.project['id']) continue;
      final person = rows(report['workers']).firstOrNull;
      if (person == null || person['id'] != w['id']) continue;
      final history = rows(person['history']);
      final limited = (person['count'] ?? 0) > history.length;
      for (final d in dates) {
        if (d.compareTo(report['from']) < 0 || d.compareTo(report['to']) > 0)
          continue;
        if (limited &&
            (history.isEmpty || d.compareTo(history.last['date']) <= 0))
          continue;
        known.add(d);
        saved.remove(d);
      }
      for (final e in history) {
        if (e['kind'] == 'attendance' && dates.contains(e['date']))
          saved[e['date']] = e;
      }
      final today = person['day'];
      if (today != null && dates.contains(today['date']))
        saved[today['date']] = today;
    }
    final summary = anchor == null
        ? w
        : <String, dynamic>{
            'present': saved.values
                .where((e) => (e['minutes'] ?? 0) > 0)
                .length,
            'equivalent': saved.values.fold<double>(
              0,
              (a, e) =>
                  a + (e['minutes'] ?? 0) / (e['terms']?['standard'] ?? 480),
            ),
          };
    return [
      title('يومياتي'),
      choices(['أسبوعي', 'شهري'], monthly ? 1 : 0, (i) {
        setState(() => monthly = i == 1);
        range(s.today);
      }),
      pair(
        link('السابق', () => range(shift(start, -1))),
        link('التالي', () => range(shift(end, 1))),
      ),
      choices(
        ['الكل', 'حضور', 'إضافي', 'غياب', 'غير مسجّل'],
        filter,
        (i) => setState(() => filter = i),
      ),
      small,
      if (anchor != null) sub('من اليوميات المحفوظة على الهاتف', teal),
      daySummary(summary),
      gap,
      for (final day in dates)
        Builder(
          builder: (x) {
            final e = saved[day];
            if (![
              true,
              (e?['minutes'] ?? 0) > 0,
              (e?['overtime'] ?? 0) > 0,
              e?['state'] == 'غياب',
              e == null && known.contains(day),
            ][filter])
              return const SizedBox.shrink();
            if (e != null) return movement(c, s, e, tap: () => openDay(c, e));
            return Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: softBox([
                Row(
                  children: [
                    symbolTile(Icons.event_note_outlined, muted),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            dailyDate(day),
                            style: font(14, FontWeight.w500),
                          ),
                          sub(
                            known.contains(day)
                                ? 'غير مسجّل'
                                : 'لا توجد نسخة محلية لهذا اليوم',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ], color: Colors.white),
            );
          },
        ),
    ];
  }
}
