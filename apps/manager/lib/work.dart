part of 'main.dart';

List<Widget> categories(BuildContext c, Session s, bool period) => [
  for (final (i, r) in rows(s.data['categories']).indexed)
    stageCard(c, s, i, r, recentOnly: period, open: () => jobs(c, s, i)),
];

Widget stageCard(
  BuildContext c,
  Session s,
  int category,
  RowData row, {
  bool recentOnly = false,
  VoidCallback? open,
}) {
  final RowData v = recentOnly ? row['recent'] : row;
  final detail = open == null;
  final int qty = v['qty'],
      paid = v['full'],
      part = v['partial'],
      unknown = v['unknown'];
  final int unpaid = qty - paid - part - unknown;
  final int amount = v['amount'],
      allocated = v['allocated'],
      remaining = v['remaining'];
  final int recent = row['recent']['qty'];
  final List<(String, int, Color)> states = [
    ('مدفوع بالكامل', paid, jade),
    ('مدفوع جزئياً', part, azure),
    ('غير مدفوع', unpaid, bronze),
    ('بانتظار التسعير', unknown, lilac),
  ];
  Widget status((String, int, Color) v) => Container(
    decoration: BoxDecoration(
      color: v.$3.withValues(alpha: .055),
      borderRadius: radius(12),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    child: Row(
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: v.$3, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Expanded(child: Text(v.$1, style: font(13, FontWeight.w500, muted))),
        const SizedBox(width: 4),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 52),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('${v.$2}', style: font(16, FontWeight.w700, v.$3)),
          ),
        ),
      ],
    ),
  );
  final empty = qty == 0;
  final title = Row(
    children: [
      Container(
        width: detail ? 72 : 57,
        height: detail ? 72 : 57,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: mist, borderRadius: radius(17)),
        child: art(icons[category], detail ? 66 : 51),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              cats[category],
              style: font(detail ? 21 : 17, FontWeight.w700, ocean),
            ),
            if (detail)
              sub('وحدة العد · ${row['unit']}')
            else if (empty)
              sub(recentOnly ? 'لا إنجازات في الفترة' : 'لا إنجازات بعد')
            else
              sub('$qty ${row['unit']}'),
          ],
        ),
      ),
      if (!detail)
        const Icon(FluentIcons.chevron_left_24_regular, size: 18, color: muted),
    ],
  );
  return Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: radius(22),
        side: const BorderSide(color: line),
      ),
      child: InkWell(
        borderRadius: radius(22),
        enableFeedback: false,
        onTap: clicked(open),
        child: Padding(
          padding: EdgeInsets.all(detail ? 17 : 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              title,
              if (detail) ...[
                gap,
                quantityStrip([
                  ('السابق', qty - recent, muted),
                  ('الجديد', recent, teal),
                  ('الإجمالي', qty, ocean),
                ]),
                gap,
                strong('حالة سداد الوحدات'),
              ],
              if (!empty) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: radius(5),
                  child: SizedBox(
                    height: 9,
                    child: Row(
                      children: [
                        for (final item in states)
                          if (item.$2 > 0)
                            Expanded(
                              flex: item.$2,
                              child: ColoredBox(
                                color: item.$3,
                                child: const SizedBox.expand(),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
                small,
              ],
              if (detail) ...[
                if (empty) small,
                twoUp(status(states[0]), status(states[1]), minWidth: 270),
                small,
                twoUp(status(states[2]), status(states[3]), minWidth: 270),
                const Divider(height: 22),
                infoLine(
                  unknown > 0 ? 'قيمة الأعمال المسعّرة' : 'قيمة الأعمال',
                  s.cash(amount),
                  icon: Icons.receipt_long_outlined,
                  highlight: true,
                  color: ocean,
                ),
                small,
                twoUp(
                  metricBox(
                    'المدفوع',
                    s.cash(allocated),
                    green,
                    icon: Icons.check_circle_outline_rounded,
                  ),
                  metricBox(
                    'المتبقي',
                    s.cash(remaining),
                    bronze,
                    icon: Icons.account_balance_wallet_outlined,
                  ),
                  minWidth: 245,
                ),
                if (unknown > 0) ...[
                  small,
                  sub('المبالغ تخص الأعمال المسعّرة فقط.', lilac),
                ],
              ] else if (!empty) ...[
                Wrap(
                  spacing: 15,
                  runSpacing: 4,
                  children: [
                    for (final item in states)
                      if (item.$2 > 0)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: item.$3,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                '${item.$1}  ${item.$2}',
                                style: font(13, FontWeight.w600, item.$3),
                              ),
                            ),
                          ],
                        ),
                  ],
                ),
                if (amount > 0) ...[
                  const Divider(height: 22),
                  twoUp(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        sub(unknown > 0 ? 'قيمة المسعّر' : 'قيمة الأعمال'),
                        amountText(s.cash(amount), size: 16, color: ocean),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        sub('المتبقي'),
                        amountText(
                          s.cash(remaining),
                          size: 16,
                          color: remaining > 0 ? bronze : green,
                        ),
                      ],
                    ),
                    minWidth: 232,
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

void work(BuildContext c, Session s, {RowData? plan}) {
  edit(
    c,
    s,
    'تسجيل شغل',
    'createWorkBatch',
    (f) {
      final rates = rows(effective(s.project['prices'], f.date)?['rates']);
      int value = 0, missing = 0, count = 0;
      final cells = <Widget>[];
      for (int i = 0; i < 5; i++) {
        if (plan != null && plan['cat'] != i) continue;
        final n = f.n('q$i');
        final int? price = rates.isEmpty ? null : rates[i]['price'];
        if (n > 0) {
          count++;
          if (price == null) {
            missing++;
          } else {
            value += n * price;
          }
        }
        final before = rows(s.data['categories'])[i]['qty'];
        cells.addAll([
          f.counter(
            'q$i',
            cats[i],
            "${rates.isEmpty ? '' : rates[i]['unit']} • ${s.cash(price)}",
            image: icons[i],
          ),
          if (n > 0)
            sub(
              "كان $before • يصبح ${before + n}   ${price == null ? '' : s.cash(price * n)}",
              teal,
            ),
          if (n > 0 &&
              rows(s.data['jobs']).any(
                (e) => e['date'] == f.date && e['qty'] == n && e['cat'] == i,
              ))
            sub('انتبه، توجد حركة مماثلة بهذا التاريخ', amber),
          const Divider(),
        ]);
      }
      return [
        f.day(),
        ...cells,
        if (s.project['planning'] == true && plan == null)
          f.toggle('plan', 'عمل مخطّط • بلا استحقاق'),
        f.input('note', 'ملاحظة'),
        strong('$count فقرات • ${s.cash(value)}'),
        if (missing > 0) sub('غير مسعّر $missing', amber),
      ];
    },
    (f) {
      if ([for (int i = 0; i < 5; i++) f.n('q$i')].any((x) => x < 0))
        throw 'كمية سالبة';
      final lines = [
        for (int i = 0; i < 5; i++)
          if (f.n('q$i') > 0)
            {'cat': i, 'qty': f.n('q$i'), 'plan': plan?['id']},
      ];
      if (lines.isEmpty) throw 'أضف كمية أولاً';
      return {...f.v, 'lines': lines};
    },
    save: 'حفظ الشغل',
  );
}

void jobs(BuildContext c, Session s, [int? cat]) {
  int status = 0;
  page(c, 'شغل الموقع', (x, set) {
    final list = rows(s.data['jobs']).where(
      (e) =>
          (cat == null || e['cat'] == cat) &&
          [
            true,
            e['allocated'] > 0 && e['remaining'] > 0,
            e['remaining'] == 0 && e['price'] != null,
            e['remaining'] > 0,
            e['pending'] == true,
          ][status],
    );
    final v = cat == null ? null : rows(s.data['categories'])[cat!];
    return [
      periods(x, s),
      small,
      choices(
        ['الكل', ...cats],
        (cat ?? -1) + 1,
        (i) => set(() => cat = i == 0 ? null : i - 1),
      ),
      small,
      if (v != null) stageCard(x, s, cat!, v) else ...categories(x, s, false),
      if (s.project['planning'] == true &&
          rows(s.data['plans']).any((e) => cat == null || e['cat'] == cat)) ...[
        section('عمل مخطّط'),
        for (final e in rows(
          s.data['plans'],
        ).where((e) => cat == null || e['cat'] == cat))
          tile(
            '${cats[e['cat']]} • باقي ${e['left']}',
            () => work(x, s, plan: e),
            detail: 'تسجيل تنفيذ',
            image: icons[e['cat']],
          ),
      ],
      button('تسجيل جديد', () => work(x, s)),
      gap,
      section('الإنجازات لغاية ${isolate(dateDisplay(s.to))}'),
      choices(
        ['الكل', 'جزئي', 'مدفوع', 'متبقي', 'غير مسعّر'],
        status,
        (i) => set(() => status = i),
      ),
      small,
      if (list.isEmpty)
        empty(status == 0 ? 'لا إنجازات بعد' : 'لا توجد إنجازات مطابقة'),
      for (final e in list) movement(x, s, e, tap: () => inspect(x, s, e)),
    ];
  }, session: s);
}

void inspect(BuildContext c, Session s, RowData e) {
  final category = e['kind'] == 'work';
  details(
    c,
    s,
    e,
    extras: [
      Builder(
        builder: (x) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (category) ...[
              if (e['price'] == null)
                button(
                  'تسعير الدفعة',
                  () => edit(
                    x,
                    s,
                    'تثبيت السعر',
                    'priceWork',
                    (f) => [
                      f.input('price', 'سعر الوحدة', money: true),
                      f.input('reason', 'السبب'),
                    ],
                    (f) => {...f.v, 'job': e['id']},
                    review: (f) => s.cash(f.n('price') * e['qty']),
                  ),
                ),
              button(
                'تصحيح الكمية',
                () => edit(
                  x,
                  s,
                  'تصحيح الكمية',
                  'correctWork',
                  (f) => [
                    f.counter('qty', cats[e['cat']], e['unit']),
                    f.input('reason', 'سبب التصحيح'),
                    if (f.n('qty') < e['qty'])
                      f.toggle(
                        'release',
                        'إرجاع التخصيص الزائد إلى السند الأصلي ضمن التصحيح',
                      ),
                  ],
                  (f) => {...f.v, 'job': e['id']},
                  initial: {'qty': e['qty']},
                  review: (f) =>
                      "كان ${e['qty']} • يصبح ${f.n('qty')}\nراجع التخصيصات قبل التخفيض",
                ),
                outline: true,
              ),
            ],
            if (category || e['kind'] == 'receipt') ...[
              section('التخصيصات'),
              for (final a in rows(
                s.data['allocations'],
              ).where((a) => a['job'] == e['id'] || a['receipt'] == e['id']))
                movement(x, s, a, tap: () => inspect(x, s, a)),
            ],
            if (e['kind'] == 'attendance' && e['pending'] == true)
              button(
                'استكمال التسعير',
                () => edit(
                  x,
                  s,
                  'تسعير اليومية',
                  'priceAttendance',
                  (f) => [
                    if (e['terms']['day'] == null)
                      f.input('day', 'الأجر اليومي', money: true),
                    if (e['terms']['extra'] == null && e['overtime'] > 0)
                      f.input(
                        'extra',
                        e['terms']['factor']
                            ? 'معامل بالمئة'
                            : 'سعر الساعة الإضافية',
                        numeric: true,
                      ),
                    f.input('reason', 'سبب التثبيت'),
                  ],
                  (f) => {...f.v, 'entry': e['id']},
                  review: (_) => 'اعتماد السعر لهذه اليومية فقط؟',
                ),
              ),
            if (e['kind'] == 'attendance')
              button(
                'تصحيح اليومية',
                () => attendance(
                  x,
                  s,
                  worker: e['worker'],
                  date: e['date'],
                  replace: e,
                ),
              ),
            if ([
              'allocation',
              'receipt',
              'payment',
              'return',
              'adjust',
            ].contains(e['kind']))
              button(
                'عكس الحركة',
                () => edit(
                  x,
                  s,
                  'عكس الحركة',
                  e['kind'] == 'allocation' ? 'undoAllocation' : 'reverseEntry',
                  (f) => [f.day(), f.input('reason', 'سبب العكس')],
                  (f) => {...f.v, 'entry': e['id']},
                  review: (f) =>
                      "عكس سند ${e['version']} • ${s.cash(e['value'] ?? e['amount'])}",
                ),
                outline: true,
              ),
          ],
        ),
      ),
    ],
  );
}
