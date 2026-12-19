part of 'main.dart';

List<Widget> teamPage(
  BuildContext c,
  Session s,
  int tab,
  int filter,
  TextEditingController search,
  ValueChanged<int> change,
  ValueChanged<int> select,
  VoidCallback update,
) {
  final list = s.workers
      .where(
        (w) =>
            searchKey(
              "${w['name']} ${w['code']} ${w['phone']}",
            ).contains(searchKey(search.text)) &&
            (filter == 5) == (w['archived'] == true) &&
            [
              true,
              w['day'] == null,
              w['balance'] > 0,
              w['balance'] < 0,
              w['day']?['state']?.startsWith('إجازة') == true,
              true,
            ][filter],
      )
      .toList();
  return [
    pair(title('العمال'), link('إضافة عامل', () => newWorker(c, s))),
    sub('${active(s).length} نشط • رصيد هذا المشروع'),
    choices(['قائمة العمال', 'سجل الأسبوع'], tab, change),
    small,
    if (tab == 0) ...[
      field('بحث بالاسم أو الرمز أو الهاتف', search, change: (_) => update()),
      choices(
        [
          'الكل',
          'لم يسجّل اليوم',
          'له مستحقات',
          'عليه سلفة',
          'بإجازة',
          'مؤرشف',
        ],
        filter,
        select,
      ),
      small,
      if (list.isEmpty) empty('لا يوجد عامل مطابق'),
      for (final w in list) person(c, s, w),
    ] else
      WeekGrid(s),
  ];
}

Widget person(BuildContext c, Session s, RowData w) {
  final int b = w['balance'];
  return InkWell(
    onTap: () => profile(c, s, w['id']),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: soft,
                foregroundColor: ink,
                child: Text(w['name'][0]),
              ),
              const SizedBox(width: 12),
              Expanded(child: strong(w['name'])),
              sub(w['code']),
              iconButton(
                'إجراءات ${w['name']}',
                FluentIcons.more_horizontal_24_regular,
                () => menu(c, w['name'], [
                  (
                    'تسجيل يومية',
                    'alarm_clock',
                    '',
                    () => attendance(c, s, worker: w['id']),
                  ),
                  (
                    'دفعة',
                    'money_with_wings',
                    '',
                    () => payment(c, s, worker: w['id']),
                  ),
                  (
                    'إجازة',
                    'beach_with_umbrella',
                    '',
                    () => leave(c, s, w['id']),
                  ),
                  ('فتح الحساب', 'receipt', '', () => profile(c, s, w['id'])),
                ]),
              ),
            ],
          ),
          pair(
            sub(
              "${w['day']?['state'] ?? 'غير مسجّل'} ${w['day']?['location'] ?? ''}",
            ),
            Text(
              w['pending'] > 0
                  ? 'أجر غير مكتمل'
                  : b == 0
                  ? 'متوازن'
                  : "${b > 0 ? 'له' : 'عليه'} ${s.cash(b.abs())}",
              style: font(16, FontWeight.w600, b < 0 ? amber : green),
            ),
          ),
        ],
      ),
    ),
  );
}

List<Widget> policy(Draft f, {bool personal = false}) {
  final n = f.n('standard');
  return [
    if (personal) f.input('day', 'اليومية • فارغ لتعليق التسعير', money: true),
    f.input('standard', 'دقائق الدوام الكامل', numeric: true),
    sub(
      'الأجر الجزئي يتناسب مع الدقائق. التقريب لكل مكوّن إلى أقرب دينار والنصف للأعلى.',
    ),
    f.toggle('factor', 'معامل الإضافي بدل سعر ثابت'),
    f.input(
      'extra',
      f.v['factor'] == true
          ? 'النسبة المئوية من سعر الساعة'
          : 'سعر ساعة الإضافي',
      numeric: true,
    ),
    f.toggle('paid', 'اعتماد الإجازة المدفوعة بيومية كاملة'),
    if (personal)
      sub(
        "كامل ${f.s.cash(estimate(f.v, n, 0))} • نصف ${f.s.cash(estimate(f.v, 0, 0, half: true))} • كامل مع ساعتين ${f.s.cash(estimate(f.v, n, 120))}",
        teal,
      ),
  ];
}

void newWorker(BuildContext c, Session s, {RowData? w}) {
  final fresh = w == null;
  edit(
    c,
    s,
    fresh ? 'إضافة عامل' : 'نسخة شروط جديدة',
    fresh ? 'createWorker' : 'setTerms',
    (f) => [
      if (fresh) ...[
        f.input('name', 'اسم العامل'),
        f.input('phone', 'الهاتف • اختياري'),
        f.input('specialty', 'الاختصاص'),
        f.location(),
      ],
      f.day('date', fresh ? 'بدء العمل' : 'من أي تاريخ؟'),
      ...policy(f, personal: true),
      if (fresh) ...[
        f.input('balance', 'رصيد سابق', money: true),
        f.toggle('negative', 'الرصيد عليه'),
      ],
    ],
    (f) => {
      ...f.v,
      'worker': w?['id'],
      'balance': f.n('balance') * (f.v['negative'] == true ? -1 : 1),
    },
    initial: {
      ...(w?['current'] ?? s.project['policy'] as Map).cast<String, dynamic>(),
      'date': s.today,
    },
    review: (f) =>
        "${w?['name'] ?? f.text('name')} • ${s.cash(f.v['day'])} • ${f.n('standard')} دقيقة\nيسري من ${f.date}",
    done: (r) {
      if (fresh) profile(c, s, r['worker'], 3);
    },
  );
}

void profile(BuildContext c, Session s, String id, [int tab = 0]) {
  if (find(s.workers, id) == null) {
    message(c, 'تم الحفظ. حدّث القائمة لفتح الملف');
    return;
  }
  page(c, find(s.workers, id)!['name'], (x, set) {
    final w = find(s.workers, id)!;
    return [
      sub("${w['code']} • ${w['access']}"),
      periods(x, s),
      hero(
        s,
        w['balance'] < 0 ? 'سلفة عليه' : 'باقي له',
        'identification_card',
        w['balance'],
        [('استحقاق', w['earned']), ('قبض', w['received'])],
        'كشف',
        () => report(x, s, id),
        hint: w['pending'] > 0 ? 'غير مكتمل' : null,
      ),
      Wrap(
        children: [
          link('سجّل يومية', () => attendance(x, s, worker: id)),
          link('ادفع', () => payment(x, s, worker: id)),
          link('إجازة', () => leave(x, s, id)),
        ],
      ),
      choices(
        ['اليوميات', 'الحساب', 'الإجازات', 'الإعدادات'],
        tab,
        (i) => set(() => tab = i),
      ),
      gap,
      if (tab == 0) ...[
        strong("حضور ${w['present']} • أيام مكافئة ${w['equivalent']}"),
        for (final e in rows(
          w['history'],
        ).where((e) => e['kind'] == 'attendance'))
          movement(x, s, e, tap: () => inspect(x, s, e)),
      ],
      if (tab == 1) ...statement(x, s, w, tap: (e) => inspect(x, s, e)),
      if (tab == 2) leaveList(x, s, w),
      if (tab == 3) ...[
        panel([
          section('دخول تطبيق العامل', image: 'locked_with_key'),
          badge(w['access']),
          if (w['username'] != null) ...[
            sub(isolate(w['username'])),
            if (w['issued'] != null) sub('الإصدار ${stamp(w['issued'])}'),
          ],
          gap,
          button(
            w['username'] == null
                ? 'إنشاء بيانات الدخول'
                : 'إصدار كلمة مؤقتة جديدة',
            () => access(x, s, w),
          ),
          if (w['username'] != null)
            link('تعطيل الوصول', () => access(x, s, w, disable: true)),
        ]),
        gap,
        for (final k in ['phone', 'specialty', 'location'])
          if (w[k]?.isNotEmpty == true) sub(w[k]),
        link(
          'تحديث الملف',
          () => edit(
            x,
            s,
            'بيانات العامل',
            'editWorker',
            (f) => [
              f.input('name', 'الاسم'),
              f.input('phone', 'الهاتف'),
              f.input('specialty', 'الاختصاص'),
              f.location(),
            ],
            (f) => {...f.v, 'worker': id},
            initial: {
              for (final k in ['name', 'phone', 'specialty', 'location'])
                k: w[k],
            },
            save: 'حفظ البيانات',
          ),
        ),
        link(
          'أيام الدوام',
          () => edit(
            x,
            s,
            'جدول العمل في هذا المشروع',
            'calendar',
            (f) => [
              f.day('date', 'من تاريخ'),
              sub(
                'تُراجع الأيام المحددة عند إقفال الفترة. لا يغيّر الجدول ما سُجّل فعلاً.',
              ),
              for (final d in week) f.toggle(d, d),
            ],
            (f) => {
              'worker': id,
              'weekdays': [
                for (final (i, d) in week.indexed)
                  if (f.v[d] == true) i,
              ],
            },
            initial: {for (final d in week) d: true},
            review: (f) => week.where((d) => f.v[d] == true).join('، '),
          ),
        ),
        link(
          'سياسة رصيد الإجازات',
          () => edit(
            x,
            s,
            'منح رصيد إجازات',
            'setAllowance',
            (f) => [
              f.day('date', 'احتساب الاستخدام من'),
              f.options('type', 'النوع', marks.sublist(4)),
              f.input('grant', 'عدد الأيام الممنوحة', numeric: true),
              f.input('carry', 'المرحّل', numeric: true),
              f.input('adjustment', 'التعديل', numeric: true),
              f.toggle('negative', 'التعديل بالسالب'),
              f.input('reason', 'سبب الاعتماد'),
            ],
            (f) => {
              ...f.v,
              'worker': id,
              'adjustment':
                  f.n('adjustment') * (f.v['negative'] == true ? -1 : 1),
            },
            initial: {
              'type': marks[4],
              'grant': 0,
              'carry': 0,
              'adjustment': 0,
            },
            review: (f) =>
                'استبدال سياسة هذا النوع في المشروع وإعادة حساب المستخدم من ${f.date}؟',
          ),
        ),
        strong('شروط الأجر'),
        for (final t in rows(w['rates']))
          sub("${t['date']} • ${s.cash(t['day'])} • ${t['standard']} دقيقة"),
        link('تغيير اليومية', () => newWorker(x, s, w: w)),
        link(
          w['archived'] == true ? 'إلغاء الأرشفة' : 'أرشفة العامل',
          () => edit(
            x,
            s,
            'أرشفة العامل',
            'archiveWorker',
            (f) => [sub('سيبقى الحساب محفوظاً')],
            (f) => {'worker': id},
            save: 'تأكيد',
          ),
        ),
      ],
    ];
  }, session: s);
}

void access(BuildContext c, Session s, RowData w, {bool disable = false}) {
  final fresh = w['username'] == null;
  edit(
    c,
    s,
    'دخول تطبيق العامل',
    disable
        ? 'disableAccess'
        : fresh
        ? 'createWorkerAccess'
        : 'reissueActivation',
    (f) => [
      if (!disable) f.input('username', 'اسم المستخدم'),
      if (!fresh) f.input('password', 'كلمة مرور المدير', secret: true),
      if (!disable) f.input('hours', 'مدة الصلاحية بالساعات', numeric: true),
      sub('عند إعادة الإصدار يُلغى الدخول السابق.'),
    ],
    (f) => {...f.v, 'worker': w['id']},
    initial: {
      'hours': 24,
      'username':
          w['username'] ??
          "${w['code'].toLowerCase()}.${operationId().substring(0, 5)}",
    },
    save: disable ? 'تعطيل' : 'إصدار',
    done: (r) {
      if (disable) return;
      if (r['temporary'] == null) {
        message(c, 'صدر الرمز ولم يصل، أعد الإصدار');
        return;
      }
      bool hidden = true;
      final name = r['username'],
          until = stamp(
            DateTime.fromMillisecondsSinceEpoch(
              r['until'],
              isUtc: true,
            ).toIso8601String(),
          );
      final text =
          "هلا ${w['name']}، هذا دخولك لتطبيق سِجلّ العامل.\nاسم المستخدم $name\nكلمة المرور المؤقتة ${r['temporary']}\nصالحة لغاية $until بتوقيت بغداد وتُستخدم مرة واحدة.\nاختَر كلمة مرور خاصة بك عند أول دخول، ولا تشاركها مع أي شخص.";
      page(
        c,
        'بيانات الدخول',
        (x, set) => [
          panel([
            strong(isolate(name)),
            sub('كلمة المرور المؤقتة'),
            pair(
              Text(hidden ? '••••••••' : isolate(r['temporary'])),
              iconButton(
                'إظهار أو إخفاء',
                FluentIcons.eye_24_regular,
                () => set(() => hidden = !hidden),
              ),
            ),
            sub('لغاية $until • لن تظهر بعد الإغلاق'),
            link('نسخ اليوزر', () => share(x, name, copy: true)),
            link('نسخ بيانات الدخول', () => share(x, text, copy: true)),
            button('مشاركة عبر واتساب', () => share(x, text)),
          ]),
        ],
      );
    },
  );
}

void attendance(
  BuildContext c,
  Session s, {
  String? worker,
  String? date,
  RowData? replace,
}) {
  final people = active(
    s,
  ).where((w) => worker == null || w['id'] == worker).toList();
  if (people.isEmpty) {
    message(c, 'أضف عاملاً نشطاً أولاً');
    return;
  }
  List<RowData> changes(Draft f) {
    final changes = <RowData>[];
    for (final w in people) {
      final k = w['id'], state = f.v[k];
      if (state == null ||
          replace == null && f.date == s.today && w['day'] != null)
        continue;
      final t = effective(w['rates'], f.date);
      final standard = t?['standard'] ?? 0;
      final segments = <RowData>[];
      int minutes = f.n('m$k'), extra = f.n('e$k');
      if (state == 'ساعات' && f.v['range$k'] == true) {
        int net = 0;
        for (int i = 0; i < (f.v['two$k'] == true ? 2 : 1); i++) {
          final a = f.n('start$i$k'),
              b = f.n('end$i$k'),
              pause = f.n('pause$i$k');
          if (i == 0 &&
              b < a &&
              f.v['overnight$k'] == true &&
              f.v['two$k'] != true &&
              b > 0) {
            final tomorrow = shift(f.date, 1);
            final int nextStandard =
                effective(w['rates'], tomorrow)?['standard'] ?? 0;
            if (nextStandard > 0) {
              changes.add({
                'date': tomorrow,
                'worker': k,
                'state': 'ساعات',
                'minutes': b > nextStandard ? nextStandard : b,
                'overtime': b > nextStandard ? b - nextStandard : 0,
                'confirmExtra': true,
                'segments': [
                  {'start': 0, 'end': b, 'location': f.text('place$i$k')},
                ],
              });
            }
          }
          final end =
              i == 0 &&
                  b < a &&
                  f.v['overnight$k'] == true &&
                  f.v['two$k'] != true
              ? 1440
              : b;
          net += end - a - pause;
          segments.add({
            'start': a,
            'end': end,
            'project': f.v['project$i$k'] ?? s.project['id'],
            'pause': pause,
            'location': f.text('place$i$k'),
          });
        }
        minutes = net > standard ? standard : net;
        extra = net - minutes;
      }
      changes.add({
        'worker': k,
        'state': state,
        'minutes': minutes,
        'overtime': marks.indexOf(state) < 3 ? extra : 0,
        'confirmExtra': true,
        'segments': segments,
        'location': f.text('loc$k').isEmpty
            ? f.text('location')
            : f.text('loc$k'),
        'replace': replace?['id'],
        'replaceAll': f.v['replaceAll'] == true,
        'reason': f.text('reason'),
      });
    }
    return changes;
  }

  String summary(Draft f) {
    final list = changes(f);
    int total = 0, pending = 0;
    for (final row in list) {
      final t = effective(find(people, row['worker'])!['rates'], f.date);
      final status = marks.indexOf(row['state']);
      final value = status == 3 || status == 5
          ? 0
          : estimate(
              t ?? {},
              status == 2 ? row['minutes'] : t?['standard'] ?? 0,
              row['overtime'],
              half: status == 1,
            );
      if (value == null) {
        pending++;
      } else {
        total += value;
      }
    }
    return 'تغييرات ${list.length} • الإجمالي ${s.cash(total)} • غير مسعّر $pending';
  }

  edit(
    c,
    s,
    'يوميات العمال',
    'saveAttendanceBatch',
    (f) => [
      if (replace == null) ...[
        f.day(),
        Wrap(
          children: [
            link('السابق', () => f.put('date', shift(f.date, -1))),
            link('اليوم', () => f.put('date', s.today)),
            link('التالي', () => f.put('date', shift(f.date, 1))),
          ],
        ),
      ],
      sub(pretty(f.date)),
      f.location(),
      if (worker == null)
        link('تايم كامل لغير المسجلين', () async {
          final list = rows(
            (await s.read(start: f.date, end: f.date))['workers'],
          );
          if (!f.c.mounted) return;
          final targets = people
              .where(
                (w) =>
                    f.v[w['id']] == null &&
                    !rows(
                      find(list, w['id'])?['history'],
                    ).any((e) => e['kind'] == 'attendance'),
              )
              .toList();
          if (await confirm(
            f.c,
            'تحديد غير المسجلين',
            'تسجيل ${targets.length} • استُبعد ${people.length - targets.length} مسجّل أو محدد',
          )) {
            for (final w in targets) {
              f.put(w['id'], 'كامل');
            }
          }
        }),
      for (final w in people)
        Builder(
          builder: (_) {
            final k = w['id'];
            if (replace == null && f.date == s.today && w['day'] != null)
              return sub("${w['name']} • ${w['day']['state']} مسجّل سابقاً");
            final state = f.v[k];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Divider(),
                strong(w['name']),
                choices(
                  ['كامل', 'نصف', 'خيارات'],
                  state == null ? -1 : marks.indexOf(state).clamp(0, 2),
                  (i) {
                    if (i < 2) {
                      f.put(k, state == marks[i] ? null : marks[i]);
                    } else {
                      f.put('more$k', true);
                    }
                  },
                ),
                if (f.v['more$k'] == true) f.options(k, 'الحالة', marks),
                if (state != null && marks.indexOf(state) < 3) ...[
                  f.input('loc$k', 'موقع خاص • اختياري'),
                  if (w['location']?.isNotEmpty == true)
                    link(
                      'استخدم الموقع المعتاد • ${w['location']}',
                      () => f.put('loc$k', w['location']),
                    ),
                  if (effective(w['rates'], f.date) case final t?)
                    sub(
                      'اليومية ${s.cash(t['day'])} • الإضافي ${t['factor'] == true && t['extra'] != null ? "${t['extra']}٪" : s.cash(t['extra'])}',
                    ),
                  if (state == 'ساعات')
                    f.toggle('range$k', 'تحديد البداية والنهاية'),
                  if (state == 'ساعات' && f.v['range$k'] == true) ...[
                    f.toggle('two$k', 'موقع ثانٍ'),
                    if (f.v['two$k'] != true && f.n('end0$k') < f.n('start0$k'))
                      f.toggle(
                        'overnight$k',
                        'تأكيد التقسيم عند منتصف الليل • الاستراحة في اليوم الأول',
                      ),
                    for (
                      int i = 0;
                      i < (f.v['two$k'] == true ? 2 : 1);
                      i++
                    ) ...[
                      f.input('place$i$k', 'الموقع ${i + 1}'),
                      if ((w['assigned']?.length ?? 0) > 1)
                        f.select(
                          'project$i$k',
                          'المشروع • الافتراضي ${s.project['name']}',
                          {
                            for (final p in rows(s.data['projects']))
                              if (w['assigned'].contains(p['id']))
                                p['id']: p['name'] as String,
                          },
                        ),
                      for (final a in ['start', 'end'])
                        tile(
                          a == 'start' ? 'بدء' : 'انتهاء',
                          () async {
                            final time = await showTimePicker(
                              context: f.c,
                              initialTime: TimeOfDay(
                                hour: a == 'start' ? 8 : 16,
                                minute: 0,
                              ),
                            );
                            if (time != null)
                              f.put('$a$i$k', time.hour * 60 + time.minute);
                          },
                          end: Text(clock(f.n('$a$i$k'))),
                        ),
                      f.input('pause$i$k', 'استراحة بالدقائق', numeric: true),
                    ],

                    for (final row in changes(f).where((e) => e['worker'] == k))
                      sub(
                        "عادي ${row['minutes']} د • إضافي ${row['overtime']} د",
                      ),
                  ] else ...[
                    if (state == 'ساعات')
                      f.input(
                        'm$k',
                        'الدقائق العادية • 6 ساعات = 360',
                        numeric: true,
                      ),
                    link('+ وقت إضافي', () => f.put('extra$k', true)),
                    if (f.v['extra$k'] == true) ...[
                      Wrap(
                        children: [
                          for (int i = 2; i <= 4; i++)
                            link('$i س', () => f.put('e$k', i * 60)),
                        ],
                      ),
                      f.input('e$k', 'دقائق إضافية', numeric: true),
                    ],
                  ],
                ],
              ],
            );
          },
        ),
      if (replace?['split'] == true)
        f.toggle('replaceAll', 'استبدال جميع مقاطع اليوم في المشاريع المرتبطة'),
      if (replace != null) f.input('reason', 'سبب التصحيح الظاهر للعامل'),
      strong(summary(f)),
    ],
    (f) {
      final list = changes(f);
      if (list.isEmpty) throw 'اختر حالة عامل واحد على الأقل';
      return {'rows': list};
    },
    initial: {'date': date ?? s.today},
    review: summary,
  );
}

void leave(BuildContext c, Session s, [String? id]) {
  if (s.workers.isEmpty) {
    newWorker(c, s);
    return;
  }
  List<RowData> selected(Draft f) => [
    for (final d in between(f.date, f.text('end')))
      if (f.v[d] != false)
        {
          'date': d,
          'worker': f.v['worker'],
          'state': f.v['paid$d'] == true ? marks[4] : marks[5],
          'note': f.text('note'),
          'internal': f.text('internal'),
        },
  ];
  edit(
    c,
    s,
    'تسجيل إجازة',
    'saveAttendanceBatch',
    (f) => [
      pickWorker(f),
      f.day('date', 'من'),
      f.day('end', 'إلى'),
      for (final d in between(f.date, f.text('end')).take(367)) ...[
        CheckboxListTile(
          value: f.v[d] != false,
          onChanged: (x) => f.put(d, x),
          title: Text(pretty(d)),
        ),
        if (f.v[d] != false) f.toggle('paid$d', 'مدفوعة'),
      ],
      f.input('note', 'ملاحظة للعامل'),
      f.input('internal', 'ملاحظة خاصة'),
    ],
    (f) {
      if (dt(f.text('end')).difference(dt(f.date)).inDays > 366)
        throw 'اختر فترة أقصر من سنة';
      return {'rows': selected(f)};
    },
    initial: {'worker': id ?? s.workers.first['id'], 'end': s.today},
    review: (f) =>
        "عدد الأيام ${selected(f).length} • منها مدفوع ${selected(f).where((e) => e['state'] == marks[4]).length}",
  );
}

class WeekGrid extends StatefulWidget {
  const WeekGrid(this.s, {super.key});
  final Session s;
  @override
  State<WeekGrid> createState() => _WeekGrid();
}

class _WeekGrid extends State<WeekGrid> {
  final names = ScrollController(), grid = ScrollController();
  bool syncing = false;
  void follow(ScrollController a, ScrollController b) {
    if (syncing ||
        !a.hasClients ||
        !b.hasClients ||
        !b.position.hasContentDimensions)
      return;
    syncing = true;
    try {
      b.jumpTo(a.offset.clamp(0, b.position.maxScrollExtent));
    } finally {
      syncing = false;
    }
  }

  @override
  void initState() {
    super.initState();
    names.addListener(() => follow(names, grid));
    grid.addListener(() => follow(grid, names));
  }

  @override
  void dispose() {
    names.dispose();
    grid.dispose();
    super.dispose();
  }

  late String start = saturday(widget.s.today);
  late Future<RowData> data = load();
  late int version = widget.s.data['version'];
  @override
  void didUpdateWidget(covariant WeekGrid old) {
    super.didUpdateWidget(old);
    if (version != widget.s.data['version']) {
      version = widget.s.data['version'];
      data = load();
    }
  }

  Future<RowData> load() => widget.s.read(start: start, end: shift(start, 6));
  void move(int n) => setState(() {
    start = shift(start, n);
    data = load();
  });
  @override
  Widget build(BuildContext c) {
    final s = widget.s;
    final h = MediaQuery.textScalerOf(c).scale(76);
    Widget cell(
      String value,
      VoidCallback run, {
      String? semantics,
      double width = 68,
      bool today = false,
    }) => Semantics(
      label: semantics,
      excludeSemantics: semantics != null,
      button: true,
      onTap: run,
      child: InkWell(
        onTap: run,
        child: Container(
          alignment: Alignment.center,
          width: width,
          height: h,
          decoration: BoxDecoration(
            color: today ? const Color(0xffe6f4f2) : Colors.white,
            border: Border.all(color: line),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, textAlign: TextAlign.center, style: font(14)),
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        pair(
          link('الأسبوع السابق', () => move(-7)),
          link('التالي', () => move(7)),
        ),
        sub(isolate(start)),
        small,
        FutureBuilder<RowData>(
          future: data,
          builder: (x, snap) {
            if (snap.hasError) return link('إعادة المحاولة', () => move(0));
            if (!snap.hasData) return const LinearProgressIndicator();
            final all = rows(snap.data!['workers']);
            final dates = between(start, shift(start, 6));
            final scale = MediaQuery.textScalerOf(c).scale(14) / 14;
            final dayWidth = 68.0 * scale.clamp(1, 2);
            final nameWidth = 84.0 * scale.clamp(1, 1.5);
            final summaryWidth = 146.0 * scale.clamp(1, 2);
            Widget attendanceCell(RowData w, String d) {
              final e = rows(w['history'])
                  .where((e) => e['kind'] == 'attendance' && e['date'] == d)
                  .firstOrNull;
              return cell(
                e == null
                    ? '—'
                    : e['state'] == 'ساعات'
                    ? clock(e['minutes'])
                    : symbols[marks.indexOf(e['state'])],
                () => e == null
                    ? attendance(c, s, date: d, worker: w['id'])
                    : inspect(c, s, e),
                width: dayWidth,
                today: d == s.today,
                semantics:
                    "${w['name']} ${pretty(d)} ${e?['state'] ?? 'غير مسجل'} إضافي ${e?['overtime'] ?? 0} دقيقة",
              );
            }

            Widget fixedColumn(
              Widget header,
              ScrollController controller,
              Widget Function(RowData) buildRow,
            ) {
              return Column(
                children: [
                  header,
                  Expanded(
                    child: ListView.builder(
                      physics: const ClampingScrollPhysics(),
                      controller: controller,
                      itemExtent: h,
                      itemCount: all.length,
                      itemBuilder: (c, index) => buildRow(all[index]),
                    ),
                  ),
                ],
              );
            }

            return SizedBox(
              height: h * (1 + all.length.clamp(0, 6)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: nameWidth,
                    child: fixedColumn(
                      cell('العامل', () => move(0), width: nameWidth),
                      names,
                      (w) => cell(
                        w['name'],
                        () => profile(c, s, w['id']),
                        width: nameWidth,
                      ),
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: 7 * dayWidth + summaryWidth,
                        child: fixedColumn(
                          Row(
                            children: [
                              for (final (i, d) in dates.indexed)
                                cell(
                                  '${week[i]}\n${dt(d).day}',
                                  () => attendance(c, s, date: d),
                                  width: dayWidth,
                                  today: d == s.today,
                                ),
                              cell(
                                'مكافئ • إضافي • أجر',
                                () => move(0),
                                width: summaryWidth,
                              ),
                            ],
                          ),
                          grid,
                          (w) => Row(
                            children: [
                              for (final day in dates) attendanceCell(w, day),
                              cell(
                                "${w['equivalent']} • ${s.cash(w['extra'], unit: false)}\n${s.cash(w['earned'], unit: false)}",
                                () => profile(c, s, w['id']),
                                width: summaryWidth,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        gap,
        sub(
          'X كامل • / نصف • س ساعات • غ غياب • إ م إجازة مدفوعة • إ غير مدفوعة • — غير مسجّل',
        ),
      ],
    );
  }
}
