part of 'main.dart';

List<Widget> categories(BuildContext c, Session s, bool period) {
  return [
    for (final (i, r) in rows(s.data['categories']).indexed)
      Builder(
        builder: (ctx) {
          final v = period ? r['recent'] : r;
          return Padding(padding: const EdgeInsets.only(bottom:10),child:InkWell(
            borderRadius:radius(18),enableFeedback:false,onTap:clicked(()=>jobs(c,s,i)),child:panel([
              Row(children:[art(icons[i],60),const SizedBox(width:12),Expanded(child:strong(cats[i])),const Icon(FluentIcons.chevron_left_24_regular,color:muted)]),
              small,
              Row(children:[
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[sub('المنجز'),title("${v['qty']}")])),
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[sub('المسدّد',green),title("${v['full']}")])),
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[sub('المتبقّي',amber),title("${v['qty']-v['full']-v['unknown']}")])),
              ]),
              if(v['qty']>0) LinearProgressIndicator(value:(v['full']/v['qty']).clamp(0.0,1.0).toDouble(),color:teal,backgroundColor:soft,borderRadius:radius(10)),
              if(v['partial']>0) sub("جزئي ${v['partial']}",amber),
              if(v['unknown']>0) sub("تحتاج تسعيراً ${v['unknown']}",amber),
              small,pair(sub('قيمة الأعمال'),strong(s.cash(v['amount']))),
              pair(sub('المبلغ المتبقي'),Text(s.cash(v['remaining']),style:font(17,FontWeight.w700,teal))),
            ])));
        },
      ),
  ];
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
  page(c, cat == null ? 'كل أعمال الموقع' : cats[cat], (x, set) {
    final list = rows(s.data['jobs']).where(
      (e) =>
          (cat == null || e['cat'] == cat) &&
          [
            true,
            e['partial'] == 1,
            e['remaining'] == 0 && e['price'] != null,
            e['remaining'] > 0,
            e['pending'] == true,
          ][status],
    );
    final v = cat == null ? null : rows(s.data['categories'])[cat!];
    return [
      periods(x, s),
      button('تسجيل جديد', () => work(x, s)),
      gap,
      choices(
        ['الكل', ...cats],
        (cat ?? -1) + 1,
        (i) => set(() => cat = i == 0 ? null : i - 1),
      ),
      choices(
        ['الكل', 'جزئي', 'مدفوع', 'متبقي', 'غير مسعّر'],
        status,
        (i) => set(() => status = i),
      ),
      if (v != null)
        panel([
          section(cats[cat!],image:icons[cat!]),
          sub(
            "السابق ${v['qty'] - v['recent']['qty']} • الجديد ${v['recent']['qty']} • الكل ${v['qty']}",
          ),
          sub(
            "مدفوع ${v['full']} • جزئي ${v['partial']} • قيد المراجعة ${v['unknown']}",
          ),
          sub(
            "القيمة ${s.cash(v['amount'])} • الباقي ${s.cash(v['remaining'])}",
          ),
        ])
      else
        ...categories(x, s, false),
      if (s.project['planning'] == true) ...[
        section('عمل مخطّط'),
        for (final e in rows(s.data['plans']))
          tile(
            '${cats[e['cat']]} • باقي ${e['left']}',
            () => work(x, s, plan: e),
            detail: 'تسجيل تنفيذ',
            image: icons[e['cat']],
          ),
      ],
      section('الإنجازات لغاية ${s.to}'),
      if (list.isEmpty) empty('لا إنجازات بعد'),
      for (final e in list) Padding(padding:const EdgeInsets.only(bottom:8),child:panel([movement(x,s,e,tap:()=>inspect(x,s,e))])),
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
