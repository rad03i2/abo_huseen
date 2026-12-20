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
    Future<dynamic> preview = native.invokeMethod('page', {
      'data': bytes,
      'index': index,
    });
    page(
      c,
      'معاينة الكشف',
      (ctx, set) => [
        FutureBuilder<dynamic>(
          future: preview,
          builder: (ctx, x) {
            if (x.hasError)
              return sub('تعذّرت معاينة الملف على هذا الجهاز', red);
            if (!x.hasData) return const LinearProgressIndicator();
            return Column(
              children: [
                Image.memory(x.data['image']),
                Wrap(
                  children: [
                    if (index > 0)
                      link(
                        'السابق',
                        () => set(() {
                          index--;
                          preview = native.invokeMethod('page', {
                            'data': bytes,
                            'index': index,
                          });
                        }),
                      ),
                    sub('${index + 1} / ${x.data['count']}'),
                    if (index + 1 < x.data['count'])
                      link(
                        'التالي',
                        () => set(() {
                          index++;
                          preview = native.invokeMethod('page', {
                            'data': bytes,
                            'index': index,
                          });
                        }),
                      ),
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
  'attendance' =>
    e['state'].toString().startsWith('إجازة') ? 'يومية سابقة' : e['state'],
  'payment' when e['type'] == 'سلفة' =>
    personal ? 'استلمت سلفة' : 'سلفة للعامل',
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
  bool showDate = true,
}) => entryCard(c, s, e, tap: tap, showName: showName, showDate: showDate);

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
        Row(
          children: [
            if (e['kind'] == 'work' || e['kind'] == 'plan')
              art(icons[e['cat']], 58)
            else if (e['kind'] == 'attendance')
              art('spiral_calendar', 48)
            else
              art('receipt', 48),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  strong(entryName(e, personal: !s.manager)),
                  sub(dailyDate(e['date'])),
                ],
              ),
            ),
          ],
        ),
        gap,
        softBox([
          sub(e['kind'] == 'attendance' ? 'أجر اليومية' : 'قيمة الحركة', teal),
          amountText(
            e['pending'] == true
                ? 'بانتظار التسعير'
                : s.cash(e['value'] ?? e['amount']),
            size: 24,
            color: ocean,
          ),
        ]),
        if (e['price'] != null)
          infoLine('سعر الوحدة', s.cash(e['price']), icon: Icons.sell_outlined),
        if (e['allocated'] != null && e['pending'] != true) ...[
          infoLine(
            'المدفوع',
            s.cash(e['allocated']),
            icon: Icons.check_circle_outline_rounded,
            color: green,
          ),
          infoLine(
            'المتبقي',
            s.cash(e['remaining']),
            icon: Icons.account_balance_wallet_outlined,
            color: bronze,
            highlight: true,
          ),
        ],
        if (e['balance'] != null)
          infoLine(
            'الرصيد بعد الحركة',
            s.cash(e['balance']),
            icon: Icons.account_balance_wallet_outlined,
          ),
      ], main: true),
      if (e['terms'] != null) ...[gap, shiftBreakdown(s, e)],
      gap,
      panel([
        for (final item in {
          'type': 'النوع',
          'method': 'طريقة الدفع',
          'reference': 'المرجع',
          'note': 'ملاحظة',
          'reason': 'السبب',
          if (s.manager) 'internal': 'ملاحظة داخلية',
        }.entries)
          if (e[item.key]?.isNotEmpty == true)
            infoLine(item.value, e[item.key].toString()),
        infoLine(
          'رقم السند',
          '${e['version']}',
          icon: Icons.receipt_long_outlined,
        ),
        infoLine(
          'وقت التسجيل',
          isolate(stamp(e['created'])),
          icon: Icons.access_time_rounded,
        ),
        if (s.manager && e['actor'] != null)
          infoLine(
            'سجّلها',
            isolate(e['actor']),
            icon: Icons.person_outline_rounded,
          ),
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
      Row(
        children: [
          symbolTile(Icons.date_range_rounded, teal),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                strong('ملخص الحساب'),
                sub(
                  '${isolate(dateDisplay(s.from))} – ${isolate(dateDisplay(s.to))}',
                ),
              ],
            ),
          ),
        ],
      ),
      gap,
      softBox([
        sub('رصيد نهاية الفترة', teal),
        amountText(s.cash(t['balance']), size: 25, color: ocean),
      ]),
      gap,
      twoUp(
        metricBox(
          contractor ? 'قيمة الشغل' : 'الأجور',
          s.cash(t[contractor ? 'work' : 'earned']),
          green,
          icon: Icons.trending_up_rounded,
        ),
        metricBox(
          contractor ? 'صافي الواصل' : 'المستلم',
          s.cash(t[contractor ? 'cash' : 'received']),
          azure,
          icon: Icons.payments_outlined,
        ),
        minWidth: 240,
      ),
      const Divider(height: 25),
      infoLine(
        'الرصيد السابق',
        s.cash(t['opening']),
        icon: Icons.history_rounded,
      ),
      if (!contractor) ...[
        infoLine(
          'الدوام العادي',
          s.cash(t['regular']),
          icon: Icons.access_time_rounded,
        ),
        infoLine('الإضافي', s.cash(t['extra']), icon: Icons.more_time_rounded),
        if (t['leave'] != 0) infoLine('مبالغ سابقة', s.cash(t['leave'])),
        infoLine('المُعاد', s.cash(t['returned']), icon: Icons.undo_rounded),
      ],
      if (t['other'] != 0)
        infoLine(
          'تسويات وافتتاح وعكس',
          s.cash(t['other']),
          icon: Icons.tune_rounded,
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
    section('سجل الحركات'),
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
