part of 'main.dart';

List<Widget> rates(Draft f) => [
  sub('الدنك هو الأعمدة. هل تعدّ العمود منفرداً أم مجموعة أعمدة الطابق؟'),
  for (int i = 0; i < 5; i++) ...[
    section(cats[i], image: icons[i]),
    if (i.isOdd)
      f.options('u$i', 'وحدة العد', ['عمود', 'مجموعة أعمدة'])
    else
      f.input('u$i', 'وحدة العد'),
    f.input('p$i', 'سعر الوحدة • فارغ للتسعير لاحقاً', money: true),
  ],
];
void setup(
  BuildContext c,
  Session s, {
  bool update = false,
  bool price = false,
}) {
  final p = s.project;
  final old = rows(effective(p['prices'], s.today)?['rates']);
  final root = Navigator.of(c);
  bool carry = false;
  edit(
    c,
    s,
    price
        ? 'أسعار جديدة'
        : update
        ? 'إعدادات المشروع'
        : 'مشروع جديد',
    price
        ? 'setRates'
        : update
        ? 'settings'
        : 'createProject',
    (f) => [
      if (!price) ...[
        f.input('owner', 'اسم العمل أو المدير'),
        f.input('name', 'اسم المجمّع'),
        f.input('contractor', 'اسم المقاول'),
        f.options('label', 'تسمية الطرف', ['المقاول', 'صاحب العمل']),
        f.input('currency', 'العملة'),
      ],
      if (!update) ...[
        f.day('date', price ? 'تاريخ النفاذ' : 'بداية التعامل'),
        if (!price) ...[
          f.day('book', 'تاريخ بدء استخدام التطبيق'),
          sub('قد يسبق العمل الفعلي نقل الدفتر بأشهر.'),
        ],
        ...rates(f),
      ],
      if (!price) ...[
        section('سياسة الدوام', image: 'alarm_clock'),
        ...policy(f),
        f.toggle('planning', 'تفعيل العمل المخطّط'),
        f.toggle('arabic', 'عرض الأرقام العربية'),
        for (final t in types.entries) f.toggle(t.key, 'طلبات ${t.value}'),
        if (!update)
          f.toggle('old', 'عندي حسابات قديمة • نقل الدفتر بعد الاعتماد'),
      ],
    ],
    (f) => {
      ...f.v,
      if (!price) 'standard': validWorkMinutes(f),
      'options': [
        for (final t in types.keys)
          if (f.v[t] == true) t,
      ],
      'rates': [
        for (int i = 0; i < 5; i++)
          {'unit': f.text('u$i'), 'price': f.v['p$i']},
      ],
    },
    initial: {
      if (!update && !price) ...{
        'owner': s.data['display'] ?? '',
        'currency': 'د.ع',
        'standard': 480,
        for (int i = 0; i < 5; i++) 'u$i': i.isOdd ? 'عمود' : 'م²',
      },
      if (update) ...p,
      if (update) ...p['policy'],
      'date': s.today,
      'book': s.today,
      'label': update ? p['label'] : 'المقاول',
      if (update)
        for (final k in types.keys) k: p['options'].contains(k),
      if (price)
        for (int i = 0; i < old.length; i++)
          ...'u$i,p$i'
              .split(',')
              .asMap()
              .map((k, v) => MapEntry(v, old[i][k == 0 ? 'unit' : 'price'])),
    },
    done: (_) {
      if (carry && root.mounted) opening(root.context, s);
    },
    review: (f) {
      carry = f.v['old'] == true;
      return price
          ? 'اعتماد طبقة أسعار جديدة من ${f.date} دون تعديل الإنجازات السابقة؟'
          : "${f.text('name')} • ${f.text('contractor')} • ${f.text('currency')}\nالدوام ${workHours(f.v['standard'])} ساعة";
    },
  );
}

void opening(BuildContext c, Session s) {
  final old = s.data['short'];
  edit(
    c,
    s,
    'نقل الدفتر',
    old != null ? 'expandOpening' : 'opening',
    (f) => [
      if (old != null) ...[
        strong('مطابقة ${s.cash(old['amount'])} • ${old['date']}'),
        sub(old['reference']),
        f.input('reason', 'سبب استبدال المختصر بالتفاصيل'),
      ] else ...[
        f.day('date', 'تشمل الأرقام لغاية نهاية يوم'),
        sub('تبدأ الحركات الاعتيادية في اليوم التالي. لا يتكرر الافتتاح.'),
        f.toggle('short', 'رصيد صافي مختصر'),
      ],
      if (f.v['short'] == true) ...[
        f.input('balance', 'الرصيد المؤكد', money: true),
        f.toggle('minus', 'مقدّم للمقاول'),
        f.input('reference', 'كميات مرجعية للمطابقة'),
      ] else ...[
        for (int i = 0; i < 5 + f.n('layers'); i++) ...[
          if (i >= 5)
            f.select('cat$i', 'طبقة سعر إضافية', {
              for (int j = 0; j < 5; j++) j: cats[j],
            }),
          f.counter('q$i', i < 5 ? cats[i] : 'كمية الطبقة', 'المنجَز'),
          if (f.n('q$i') > 0) ...[
            f.input('price$i', 'السعر القديم', money: true),
            f.input('full$i', 'المسدّد بالكامل', numeric: true),
            f.input('part$i', 'مبلغ جزئي', money: true),
          ],
        ],
        link('إضافة طبقة سعر قديمة', () => f.put('layers', f.n('layers') + 1)),
        f.input('general', 'سحبات عامة', money: true),
      ],
    ],
    (f) => {
      ...f.v,
      'balance': f.n('balance') * (f.v['minus'] == true ? -1 : 1),
      'lines': [
        for (int i = 0; i < 5 + f.n('layers'); i++)
          if (f.n('q$i') > 0)
            {
              'cat': i < 5 ? i : f.v['cat$i'],
              'qty': f.n('q$i'),
              'price': f.v['price$i'],
              'full': f.n('full$i'),
              'partial': f.n('part$i'),
            },
      ],
    },
    initial: {'date': old?['date'] ?? s.today},
    review: (f) =>
        "اعتماد الافتتاح لغاية ${f.date} • ${s.cash(f.v['short'] == true ? f.n('balance') * (f.v['minus'] == true ? -1 : 1) : List.generate(5 + f.n('layers'), (i) => (f.n('q$i') - f.n('full$i')) * f.n('price$i') - f.n('part$i')).fold<int>(-f.n('general'), (a, b) => a + b))}",
  );
}

void requests(BuildContext c, Session s) => page(
  c,
  'طلبات العمال',
  (x, set) => [
    if (rows(s.data['requests']).where((r) => r['type'] != 'leave').isEmpty)
      empty('لا طلبات'),
    for (final r in rows(
      s.data['requests'],
    ).where((r) => r['type'] != 'leave')) ...[
      panel([
        strong(
          "${find(s.workers, r['worker'])?['name']} • ${types[r['type']]}",
        ),
        badge(r['status']),
        sub("${r['date']} ${r['end'] ?? ''} • ${r['note']}"),
        if (r['amount'] != null) strong(s.cash(r['amount'])),
        if (r['paid'] != null) sub(r['paid'] ? 'مدفوعة' : 'غير مدفوعة'),
        if (r['status'] == 'قيد المراجعة')
          button(
            'مراجعة',
            () => edit(
              x,
              s,
              'قرار الطلب',
              'reviewRequest',
              (f) => [
                f.input('reply', 'الرد للعامل'),
                f.toggle('accept', 'قبول الطلب'),
                if (f.v['accept'] == true && r['type'] == 'correction') ...[
                  if (r['source'] == null)
                    sub('تحقق من الحركة، قد تكون صُحّحت من قبل', amber)
                  else ...[
                    sub(entryName(r['source'])),
                    strong(s.cash(r['source']['amount'])),
                    if (r['source']['kind'] == 'attendance') ...[
                      f.options('state', 'الحالة الصحيحة', attendanceMarks),
                      if (f.text('state') == 'ساعات')
                        f.input('minutes', 'الدقائق العادية', numeric: true),
                      f.input('overtime', 'دقائق الإضافي', numeric: true),
                      f.location(),
                    ] else ...[
                      f.input('amount', 'قيمة التسوية', money: true),
                      f.toggle('negative', 'تنقص الرصيد'),
                    ],
                  ],
                ],
              ],
              (f) => {
                ...f.v,
                'request': r['id'],
                'row': {...f.v, 'confirmExtra': true},
                'amount': f.n('amount') * (f.v['negative'] == true ? -1 : 1),
                'confirm': true,
              },
              review: (f) => f.v['accept'] == true
                  ? r['type'] == 'correction'
                        ? 'تصحيح الحركة والرد على العامل • ${f.text('reply')}'
                        : 'موافقة إدارية فقط، تتطلب التسوية أو التسليم حركة مستقلة'
                  : 'رفض الطلب؟',
            ),
          ),
        if (r['type'] == 'advance' && r['status'] == 'مقبول')
          button('تأكيد التسليم', () => payment(x, s, request: r)),
      ]),
      gap,
    ],
  ],
  session: s,
);
List<Widget> more(BuildContext c, Session s) => [
  title('المزيد'),
  moreProfile(s),
  if (!demo) photoControl(c, s),
  if (!demo) ...[gap, lockTile(c, s), gap],
  if (!demo)
    panel([
      tile(
        'المشرفون',
        () => supervisorList(c, s),
        image: 'role_manager',
        detail: s.data['supervisor'] == true && s.data['grant'] != 'full'
            ? 'مجموعة المشرفين'
            : 'المجموعة وإدارة الصلاحيات',
      ),
    ]),
  section('الموقع والاتفاق', image: 'building_construction'),
  panel([
    tile('كل أعمال الموقع', () => jobs(c, s)),
    tile('أسعار الفقرات', () => setup(c, s, price: true)),
    if (managesTeam(s)) ...[
      tile('إعدادات المشروع والدوام والطلبات', () => setup(c, s, update: true)),
      tile(demo ? 'جرّب بدء مشروع فارغ' : 'إنشاء موقع عمل', () => setup(c, s)),
      tile(
        s.project['archived'] == true ? 'إعادة تفعيل المشروع' : 'أرشفة المشروع',
        () => edit(
          c,
          s,
          'مراجعة الرصيد',
          'archiveProject',
          (f) => [strong(s.cash(s.data['contract']['balance'])), payroll(s)],
          (f) => {},
          save: 'تأكيد',
        ),
      ),
    ],
  ]),
  section('إدارة الفريق', image: 'rescue_workers_helmet'),
  panel([
    tile('يوميات العمال', () => attendance(c, s)),
    tile(
      'طلبات العمال',
      () => requests(c, s),
      detail:
          "قيد المراجعة ${rows(s.data['requests']).where((r) => r['status'] == 'قيد المراجعة').length}",
    ),
  ]),
  section('التقارير والكشوفات', image: 'clipboard'),
  panel([
    tile('حساب الشهر', () => report(c, s)),
    tile(
      'كشف عامل',
      () => menu(c, 'العامل', [
        for (final w in s.workers)
          (
            w['name'] as String,
            'identification_card',
            w['code'] as String,
            () => report(c, s, w['id']),
          ),
      ]),
    ),
    tile('نقل الدفتر', () => opening(c, s)),
    tile(
      'سجل التصحيحات',
      () => page(
        c,
        'سجل التصحيحات',
        (x, _) => [
          for (final e in rows(
            s.data['audit'],
          ).where((e) => e['reason']?.isNotEmpty == true))
            ListTile(
              title: Text(e['reason']),
              subtitle: sub("${e['actor']} • ${stamp(e['created'])}"),
            ),
        ],
      ),
    ),
  ]),
  ...account(c, s),
];
