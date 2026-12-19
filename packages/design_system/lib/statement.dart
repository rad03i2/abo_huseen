part of 'design_system.dart';

const native = MethodChannel('iq.sijil/share');
Future<void> share(BuildContext c, String text, {bool copy = false}) async {
  if (!await confirm(
    c,
    'سيخرج النص من التطبيق',
    text,
    ok: copy ? 'نسخ' : 'اختيار المستلم',
  ))
    return;
  try {
    if (copy) {
      await Clipboard.setData(ClipboardData(text: text));
    } else {
      await native.invokeMethod('text', text);
    }
  } catch (_) {
    if (c.mounted) await share(c, text, copy: true);
  }
}

Future<void> pdf(
  BuildContext c,
  Session s, {
  String? worker,
  String? closure,
  bool compact = false,
}) async {
  if (s.hidden) {
    message(c, 'أظهر المبالغ أولاً');
    return;
  }
  try {
    final r = await s.call({
      'action': 'pdf',
      'args': {'worker': worker, 'closure': closure, 'compact': compact},
      'project': s.project['id'],
      'from': s.from,
      'to': s.to,
    });
    final bytes = base64Decode(r['pdf']);
    if (!c.mounted) return;
    int index = 0;
    page(
      c,
      'معاينة الكشف',
      (ctx, set) => [
        FutureBuilder<dynamic>(
          future: native.invokeMethod('page', {'data': bytes, 'index': index}),
          builder: (ctx, x) {
            if (x.hasError)
              return sub('تعذّرت معاينة الملف على هذا الجهاز', red);
            if (!x.hasData) return const LinearProgressIndicator();
            return Column(
              children: [
                Image.memory(x.data['image']),
                Wrap(
                  children: [
                    if (index > 0) link('السابق', () => set(() => index--)),
                    sub('${index + 1} / ${x.data['count']}'),
                    if (index + 1 < x.data['count'])
                      link('التالي', () => set(() => index++)),
                  ],
                ),
                button('مشاركة الكشف', () async {
                  if (await confirm(
                    ctx,
                    'إرسال نسخة من الكشف؟',
                    'سيخرج الملف من التطبيق. اختر الجهة بعناية.',
                  ))
                    await native.invokeMethod('pdf', bytes);
                }),
              ],
            );
          },
        ),
      ],
    );
  } catch (_) {
    if (c.mounted) message(c, 'تعذّر إنشاء الكشف');
  }
}

String entryName(RowData e, {bool personal = false}) => switch (e['kind']) {
  'attendance' => e['state'],
  'payment' when personal => 'استلمت من المدير',
  'return' when personal => 'أعدت للمدير',
  'work' || 'plan' => '${labels[e['kind']]} • ${cats[e['cat']]} × ${e['qty']}',
  _ => labels[e['kind']] ?? 'حركة',
};
Widget movement(
  BuildContext c,
  Session s,
  RowData e, {
  VoidCallback? tap,
  bool showName = false,
}) {
  final w = find(s.workers, e['worker']);
  final name = entryName(e, personal: !s.manager);
  final int amount = e['value'] ?? e['amount'];
  return InkWell(
    onTap: tap ?? () => details(c, s, e),
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: line)),
      ),
      child: pair(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "${showName && w != null ? w['name'] + ' • ' : ''}$name",
              style: font(15, FontWeight.w600),
            ),
            sub(isolate(e['date'])),
            if (e['kind'] == 'attendance' && e['minutes'] > 0)
              sub(
                '${clock(e['minutes'])} عادي • ${clock(e['overtime'])} إضافي',
              ),
            if (e['location']?.isNotEmpty == true) sub(e['location']),
          ],
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              e['pending'] == true ? 'غير مكتمل' : s.cash(amount.abs()),
              style: font(
                15,
                FontWeight.w600,
                e['kind'] == 'receipt' ? green : ink,
              ),
            ),
            if (e['balance'] != null)
              sub('الرصيد ${s.cash(e['balance'], unit: false)}'),
          ],
        ),
      ),
    ),
  );
}

void details(
  BuildContext c,
  Session s,
  RowData e, {
  List<Widget> extras = const [],
}) {
  page(
    c,
    'تفاصيل الحركة',
    (x, _) => [
      panel([
        section(entryName(e, personal: !s.manager), image: 'receipt'),
        sub("تاريخ الحركة • ${isolate(e['date'])}"),
        strong(
          e['pending'] == true
              ? 'بانتظار التسعير'
              : s.cash(e['value'] ?? e['amount']),
        ),
        if (e['terms'] != null) ...[
          sub('اليومية • ${s.cash(e['terms']['day'])}'),
          sub(
            "العادي ${clock(e['minutes'])} من ${clock(e['terms']['standard'])} • ${s.cash(e['regular'])}",
          ),
          if (e['overtime'] > 0)
            sub(
              e['terms']['factor'] == true
                  ? 'معامل الإضافي • ${e['terms']['extra']}٪'
                  : 'سعر الساعة • ${s.cash(e['terms']['extra'])}',
            ),
          sub("الإضافي ${clock(e['overtime'])} • ${s.cash(e['extra'])}"),
          if (e['leave'] != 0) sub("أجر الإجازة • ${s.cash(e['leave'])}"),
          for (final seg in rows(e['segments']))
            sub(
              "${seg['location']} • ${clock(seg['start'])} – ${clock(seg['end'])} • استراحة ${seg['pause']} د",
            ),
          if (e['replaces'] != null) badge('تم تصحيح هذه اليومية'),
        ],
        if (e['price'] != null) sub('سعر الوحدة • ${s.cash(e['price'])}'),
        for (final k in [
          'type',
          'method',
          'reference',
          'location',
          'note',
          'reason',
          if (s.manager) 'internal',
        ])
          if (e[k]?.isNotEmpty == true) sub(e[k]),
        const Divider(),
        sub('سند ${e['version']} • سُجّل ${isolate(stamp(e['created']))}'),
        if (s.manager) sub(isolate(e['actor'])),
      ]),
      gap,
      ...extras,
    ],
  );
}

List<Widget> statement(
  BuildContext c,
  Session s,
  RowData t, {
  bool contractor = false,
  int filter = 3,
  void Function(RowData)? tap,
}) {
  final list = rows(t['history']).where(
    (e) =>
        filter == 3 || e['kind'] == ['attendance', 'payment', 'return'][filter],
  );
  return [
    panel([
      strong('خلال الفترة'),
      sub('${isolate(s.from)} – ${isolate(s.to)}'),
      const Divider(),
      for (final field
          in (contractor
                  ? {
                      'opening': 'الرصيد السابق',
                      'work': 'قيمة الشغل',
                      'cash': 'صافي الواصل',
                      if (t['other'] != 0) 'other': 'تسويات وافتتاح وعكس',
                      'balance': 'رصيد النهاية',
                    }
                  : {
                      'opening': 'الرصيد السابق',
                      'regular': 'الدوام العادي',
                      'extra': 'الإضافي',
                      'leave': 'إجازات مدفوعة',
                      'received': 'المستلم',
                      'returned': 'المُعاد',
                      if (t['other'] != 0) 'other': 'تسويات وافتتاح وعكس',
                      'balance': 'رصيد النهاية',
                    })
              .entries)
        pair(
          sub(field.value),
          Text(s.cash(t[field.key]), style: font(16, FontWeight.w600)),
        ),
      if (t['unmatched'] == true)
        sub('الرصيد مؤكد وتفاصيل الافتتاح قيد المطابقة', amber),
      if (!contractor && t['missing'] != null && t['missing'] > 0)
        sub('دوام غير مكتمل • ${t['missing']} أيام غير مسجّلة', amber),
      if (t['pending'] > 0) sub('مسودة • توجد مبالغ غير مسعّرة', amber),
      gap,
      button(
        'معاينة كشف PDF',
        () => choosePdf(c, s, worker: contractor ? null : t['id']),
        outline: true,
      ),
      link(
        'مشاركة ملخّص',
        () => share(
          c,
          "${s.project['name']} • ${contractor ? s.project['contractor'] : t['name']}\n${s.from} – ${s.to}\nرصيد سابق ${s.cash(t['opening'])}\nرصيد النهاية ${s.cash(t['balance'])}${t['pending'] > 0 ? ' • غير مكتمل' : ''}",
        ),
      ),
    ]),
    gap,
    if (!s.manager)
      for (final v in rows(s.data['closures']))
        tile(
          "نسخة ${v['version']} • ${v['date']}",
          () => choosePdf(c, s, worker: t['id'], closure: v['id']),
          detail: v['old'] ? 'سابقة' : 'معتمدة',
        ),
    strong('سجل الحركات'),
    if (list.isEmpty) empty('لا حركات في هذه الفترة'),
    for (final e in list)
      movement(c, s, e, tap: tap == null ? null : () => tap(e)),
    if (t['count'] > 100)
      link(
        'عرض المزيد',
        () => historyPage(c, s, contractor ? null : t['id'], 100),
      ),
  ];
}

Future<void> historyPage(
  BuildContext c,
  Session s,
  String? worker,
  int skip,
) async {
  final data = await s.read(skip: skip);
  final t = worker == null
      ? data['contract']
      : find(rows(data['workers']), worker);
  if (c.mounted)
    page(
      c,
      'سجل الحركات',
      (x, _) => [
        for (final e in rows(t['history'])) movement(x, s, e),
        if (skip + 100 < t['count'])
          link('التالي', () => historyPage(x, s, worker, skip + 100)),
      ],
    );
}

Widget leaveList(BuildContext c, Session s, RowData w) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    for (final b in rows(w['leaveBalances'])) ...[
      strong("${b['type']} • متبقّي ${b['remaining']}"),
      sub(
        "من ${b['from']} • ممنوح ${b['granted']} • مرحّل ${b['carry']} • تعديل ${b['adjustment']}",
      ),
      sub("مستخدم ${b['used']} • قادم ${b['upcoming']}"),
      small,
    ],
    for (final group in ['المقبلة', 'المستخدمة']) ...[
      section(group, image: 'beach_with_umbrella'),
      for (final e
          in rows(group == 'المقبلة' ? w['upcoming'] : w['history']).where(
            (e) =>
                e['state']?.startsWith('إجازة') == true &&
                ((group == 'المقبلة') == (e['date'].compareTo(s.today) > 0)),
          ))
        movement(c, s, e),
    ],
    sub('تظهر الإجازات المستخدمة خلال الفترة المحددة'),
  ],
);

void choosePdf(BuildContext c, Session s, {String? worker, String? closure}) =>
    menu(c, 'نوع الكشف', [
      (
        'مختصر',
        'clipboard',
        'ملخّص الأرصدة',
        () => pdf(c, s, worker: worker, closure: closure, compact: true),
      ),
      (
        'تفصيلي',
        'receipt',
        'كل الحركات والأرصدة',
        () => pdf(c, s, worker: worker, closure: closure),
      ),
    ]);
