part of 'main.dart';

Widget contractHero(BuildContext c, Session s) {
  final t = s.data['contract'], label = s.project['label'];
  final int b = t['balance'];
  return hero(
    s,
    b > 0
        ? 'باقي لك عند $label'
        : b < 0
        ? 'مقدّم عندك للمقاول'
        : 'الحساب متوازن',
    'briefcase',
    b,
    [('قيمة الشغل • الفترة', t['work']), ('الواصل • الفترة', t['cash'])],
    'عرض كشف $label',
    () => report(c, s),
    hint: t['pending'] > 0
        ? 'قيمة الأعمال المسعّرة فقط'
        : s.data['free'] > 0
        ? 'بلا توزيع • ${s.cash(s.data['free'])}'
        : null,
  );
}

Widget payroll(Session s) {
  int due = 0, debt = 0;
  for (final w in s.workers) {
    final int b = w['balance'];
    if (b >= 0) {
      due += b;
    } else {
      debt -= b;
    }
  }
  return panel([
    section('حساب العمال', image: 'money_bag'),
    sub('لغاية ${s.to}'),
    small,
    twoUp(
      metricBox('لهم', s.cash(due), green, icon: Icons.payments_outlined),
      metricBox(
        'عليهم',
        s.cash(debt),
        bronze,
        icon: Icons.account_balance_wallet_outlined,
      ),
      minWidth: 245,
    ),
  ]);
}

List<Widget> moneyPage(
  BuildContext c,
  Session s,
  int tab,
  ValueChanged<int> change,
  TextEditingController query,
  VoidCallback redraw,
) => [
  title('المالية'),
  sub("${s.project['name']} • ${s.project['contractor']}"),
  periods(c, s),
  choices([s.project['label'], 'العمال', 'سجل الحركات'], tab, change),
  small,
  if (tab == 0) ...[
    contractHero(c, s),
    if (s.data['short'] != null)
      link('مطابقة الدفتر المختصر', () => opening(c, s)),
    sub('رصيد المطابقة • ${s.cash(s.data['contract']['reconciliation'])}'),
    gap,
    button('استلمت دفعة', () => receipt(c, s)),
    small,
    button(
      'توزيع سحبة سابقة',
      () => receipt(c, s, allocate: true),
      outline: true,
    ),
    link('حساب الشهر', () => report(c, s)),
    ...categories(c, s, false),
    section('سندات القبض', image: 'receipt'),
    for (final e in rows(s.data['receipts']))
      tile(
        "سند ${e['version']} • ${s.cash(-e['amount'])}",
        () => inspect(c, s, e),
        detail: "${e['date']} • متاح ${s.cash(e['available'])}",
      ),
  ],
  if (tab == 1) ...[
    payroll(s),
    gap,
    button('دفع لعامل', () => payment(c, s)),
    for (final w in s.workers) person(c, s, w),
  ],
  if (tab == 2) ...[
    field(
      'بحث بالمرجع أو التاريخ أو الاسم أو النوع',
      query,
      change: (_) => redraw(),
    ),
    for (final e in rows(s.data['recent']))
      if (searchKey(
        "${entryName(e)} ${e['date']} ${e['reference']} ${find(s.workers, e['worker'])?['name']} ${e['type']}",
      ).contains(searchKey(query.text)))
        movement(c, s, e, showName: true, tap: () => inspect(c, s, e)),
  ],
];
void report(BuildContext c, Session s, [String? worker]) {
  page(c, 'حساب الشهر', (x, set) {
    final t = worker == null ? s.data['contract'] : find(s.workers, worker);
    if (t == null) return [empty('لا توجد بيانات لهذه الفترة أو لهذا العامل')];
    return [
      strong(worker == null ? s.project['contractor'] : t['name']),
      periods(x, s),
      Wrap(
        children: [
          for (int i in [-1, 0, 1])
            link(
              i < 0
                  ? 'السابق'
                  : i == 0
                  ? 'هذا الشهر'
                  : 'التالي',
              () async {
                final d = month(i == 0 ? s.today : s.from, i);
                try {
                  await s.refresh(start: d, end: shift(month(d, 1), -1));
                } catch (_) {
                  if (x.mounted) message(x, 'تعذر تحديث الفترة، حاول مجدداً');
                }
              },
            ),
        ],
      ),
      if (worker == null) ...categories(x, s, false),
      ...statement(
        x,
        s,
        t,
        contractor: worker == null,
        tap: (e) => inspect(x, s, e),
      ),
      gap,
      sub('الإقفال يشمل المشروع كله ويمنع التعديل حتى نهاية الفترة.'),
      button(
        'اعتماد وإقفال الفترة',
        () => edit(
          x,
          s,
          'إقفال الفترة',
          'closePeriod',
          (f) => [
            strong(s.project['name']),
            sub('${s.from} – ${s.to}'),
            sub("بلا توزيع ${s.cash(s.data['free'])}"),
          ],
          (f) => {'from': s.from},
          initial: {'date': s.to},
          review: (_) => 'تأكيد منع التعديل على كل حسابات المشروع حتى ${s.to}؟',
        ),
      ),
      for (final v in rows(s.data['closures']))
        tile(
          "نسخة ${v['version']} • ${v['date']}",
          () => menu(x, 'نسخة ${v['version']}', [
            (
              'معاينة النسخة المحفوظة',
              'clipboard',
              v['old'] ? 'سابقة' : 'معتمدة',
              () => choosePdf(x, s, worker: worker, closure: v['id']),
            ),
            if (!v['old'])
              (
                'إعادة فتح',
                'locked_with_key',
                'تتطلب سبباً',
                () => edit(
                  x,
                  s,
                  'إعادة فتح',
                  'reopen',
                  (f) => [f.input('reason', 'سبب إعادة الفتح')],
                  (f) => {...f.v, 'closure': v['id']},
                  review: (_) => 'تصبح هذه النسخة والنسخ اللاحقة سابقة',
                ),
              ),
          ]),
          detail: v['old'] ? 'نسخة سابقة' : 'معتمد • إعادة فتح',
        ),
    ];
  }, session: s);
}

List<Widget> metadata(Draft f) => [
  f.input('method', 'طريقة الدفع • اختياري'),
  f.input('reference', 'مرجع'),
  f.input('note', 'ملاحظة'),
];
void receipt(
  BuildContext c,
  Session s, {
  bool allocate = false,
  bool refund = false,
}) {
  final previous = allocate || refund;
  final receipts = rows(s.data['receipts'])
      .where((r) => refund ? r['returned'] < -r['amount'] : r['available'] > 0)
      .toList();
  if (previous && receipts.isEmpty) {
    message(c, 'لا يوجد سند متاح');
    return;
  }
  final jobs = rows(
    s.data['jobs'],
  ).reversed.where((j) => j['remaining'] > 0).toList();
  const methods = [
    'سحبة عامة أوزّعها لاحقاً',
    'دفعة عن فقرة',
    'توزيع بين أكثر من فقرة',
  ];
  int amount(Draft f) => allocate
      ? (find(receipts, f.v['receipt'])?['available'] ?? 0)
      : f.n('amount');
  List<RowData> lines(Draft f) => [
    for (final j in jobs)
      if (!refund &&
          f.v['mode'] != methods.first &&
          (f.v['mode'] == methods.last || j['cat'] == f.v['cat']) &&
          f.n(j['id']) > 0)
        {'job': j['id'], 'value': f.n(j['id'])},
  ];
  int used(Draft f) => lines(f).fold<int>(0, (a, e) => a + (e['value'] as int));
  String summary(Draft f) =>
      "المبلغ ${s.cash(amount(f))}\n${refund ? 'سيتم فك التخصيصات اللازمة من الأحدث أولاً' : 'وُزّع ${s.cash(used(f))} • بلا توزيع ${s.cash(amount(f) - used(f))}'}\nالرصيد ${s.cash(s.data['contract']['balance'])} ← ${s.cash(s.data['contract']['balance'] + (allocate
              ? 0
              : refund
              ? amount(f)
              : -amount(f)))}";
  edit(
    c,
    s,
    refund
        ? 'رددت للمقاول'
        : allocate
        ? 'توزيع سحبة'
        : 'استلمت من ${s.project['contractor']}',
    refund
        ? 'refundContractorPayment'
        : allocate
        ? 'allocateExistingReceipt'
        : 'receiveContractorPayment',
    (f) => [
      f.day(),
      if (previous)
        f.select('receipt', 'السند', {
          for (final r in receipts)
            r['id']:
                "${r['date']} • #${r['version']} • ${s.cash(refund ? -r['amount'] - r['returned'] : r['available'])}",
        }),
      if (!allocate)
        f.input('amount', 'المبلغ المقبوض أو المردود', money: true),
      if (!refund) ...[
        f.options('mode', 'التوزيع', allocate ? methods.sublist(1) : methods),
        if (f.v['mode'] != methods.first) ...[
          if (f.v['mode'] == methods[1])
            f.select('cat', 'الفقرة', {for (int i = 0; i < 5; i++) i: cats[i]}),
          link('اقتراح الأقدم أولاً', () {
            int left = amount(f);
            for (final j in jobs) {
              if (f.v['mode'] == methods.last || j['cat'] == f.v['cat']) {
                final int v = left < j['remaining'] ? left : j['remaining'];
                f.put(j['id'], v);
                left -= v;
              }
            }
          }),
          for (final j in jobs)
            if (f.v['mode'] == methods.last || j['cat'] == f.v['cat']) ...[
              sub(
                "${cats[j['cat']]} • ${j['date']} • سعر ${s.cash(j['price'])}",
              ),
              f.input(
                j['id'],
                "تخصيص حتى ${s.cash(j['remaining'])}",
                money: true,
              ),
              link('إضافة وحدة', () {
                final v = f.n(j['id']) + j['price'];
                f.put(j['id'], v > j['remaining'] ? j['remaining'] : v);
              }),
            ],
        ],
      ],
      if (!allocate) ...metadata(f),
      strong(summary(f)),
    ],
    (f) {
      if (used(f) > amount(f)) throw 'الموزع أكبر من المتاح';
      return {...f.v, 'confirm': true, 'lines': lines(f)};
    },
    initial: {
      'mode': allocate ? methods.last : methods.first,
      'cat': 0,
      'receipt': receipts.firstOrNull?['id'],
    },
    review: (f) => "${s.project['contractor']} • ${f.date}\n${summary(f)}",
  );
}

Widget pickWorker(Draft f) => f.select('worker', 'العامل', {
  for (final w in f.s.workers) w['id']: "${w['name']} • ${w['code']}",
});
void payment(
  BuildContext c,
  Session s, {
  String? worker,
  bool back = false,
  bool advance = false,
  RowData? request,
}) {
  if (s.workers.isEmpty) {
    newWorker(c, s);
    return;
  }
  String result(Draft f) {
    final before = find(s.workers, f.v['worker'])?['balance'] ?? 0;
    final after = before + (back ? 1 : -1) * f.n('amount');
    return "قبل ${s.cash(before)}\nبعد • ${after < 0 ? 'عليه' : 'له'} ${s.cash(after.abs())}${after < 0 && !back
        ? ' • أكّد السلفة'
        : back && after > 0
        ? ' • استرجاع زائد'
        : ''}";
  }

  edit(
    c,
    s,
    back
        ? 'استرجعت من عامل'
        : advance
        ? 'سلفة لعامل'
        : 'دفعت لعامل',
    back ? 'recordWorkerReturn' : 'postWorkerPayment',
    (f) => [
      if (request == null)
        pickWorker(f)
      else
        strong(find(s.workers, request['worker'])!['name']),
      f.day(),
      f.input('amount', 'المبلغ', money: true),
      f.options(
        'type',
        'النوع',
        back ? ['رد سلفة', 'إرجاع زائد'] : ['أجر', 'سلفة', 'تسديد رصيد سابق'],
      ),
      if (back)
        f.select('link', 'ربط بسلفة سابقة • اختياري', {
          for (final e in rows(
            find(s.workers, f.v['worker'])?['history'],
          ).where((e) => e['type'] == 'سلفة' && e['kind'] == 'payment'))
            e['id']: "${e['date']} • ${s.cash(-e['amount'])}",
        }),
      ...metadata(f),
      strong(result(f)),
    ],
    (f) => {...f.v, 'confirm': true, 'request': request?['id']},
    initial: {
      'worker': request?['worker'] ?? worker ?? s.workers.first['id'],
      'type': back
          ? 'رد سلفة'
          : request != null || advance
          ? 'سلفة'
          : 'أجر',
      'amount': request?['amount'],
    },
    review: (f) =>
        "${find(s.workers, f.v['worker'])?['name']} • ${s.cash(f.n('amount'))} • ${f.text('type')}\n${result(f)}",
  );
}

void adjust(BuildContext c, Session s) => edit(
  c,
  s,
  'تسوية موثقة',
  'adjust',
  (f) => [
    f.day(),
    f.toggle('personal', 'حساب عامل'),
    if (f.v['personal'] == true) pickWorker(f),
    f.input('amount', 'القيمة', money: true),
    f.toggle('minus', 'تنقص الحق'),
    f.input('reason', 'السبب الإلزامي'),
  ],
  (f) {
    if (f.v['personal'] == true && f.v['worker'] == null) throw 'اختر العامل';
    return {
      'worker': f.v['personal'] == true ? f.v['worker'] : null,
      'amount': f.n('amount') * (f.v['minus'] == true ? -1 : 1),
      'reason': f.text('reason'),
      'confirm': true,
    };
  },
  review: (f) =>
      'أفوّض تسجيل التسوية • ${s.cash(f.n('amount'))} • ${f.text('reason')}',
);
