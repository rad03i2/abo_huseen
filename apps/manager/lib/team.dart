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
            (filter == 4) == (w['archived'] == true) &&
            [
              true,
              w['day'] == null,
              w['balance'] > 0,
              w['balance'] < 0,
              true,
            ][filter],
      )
      .toList();
  return [
    title('العمال'),
    Row(
      children: [
        actionCard('إضافة عامل', 'identification_card', () => newWorker(c, s)),
        actionCard('يوميات العمال', 'spiral_calendar', () => attendance(c, s)),
      ],
    ),
    periods(c, s),
    sub('${active(s).length} نشط • رصيد هذا المشروع'),
    choices(['قائمة العمال', 'سجل الأسبوع'], tab, change),
    small,
    if (tab == 0) ...[
      field('بحث بالاسم أو الرمز أو الهاتف', search, change: (_) => update()),
      choices(
        ['الكل', 'لم يسجّل اليوم', 'له مستحقات', 'عليه سلفة', 'مؤرشف'],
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
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: InkWell(
      enableFeedback: false,
      onTap: clicked(() => profile(c, s, w['id'])),
      borderRadius: radius(24),
      child: panel([
        workerIdentity(
          w,
          trailing: const Icon(
            FluentIcons.chevron_left_24_regular,
            color: muted,
          ),
        ),
        const Divider(),
        pair(
          badge(dayState(w['day']?['state']), w['day'] == null ? amber : teal),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              sub(
                b < 0
                    ? 'عليه سلفة'
                    : b == 0
                    ? 'الحساب متوازن'
                    : 'باقي له',
              ),
              Text(
                s.cash(b.abs()),
                style: font(19, FontWeight.w700, b < 0 ? amber : green),
              ),
            ],
          ),
        ),
        if (w['pending'] > 0) sub('أجر غير مكتمل', amber),
      ]),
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
        f.input('phone', 'رقم الهاتف'),
        phoneControl(f),
        if (!demo) sub('يمكنك الحفظ دون رقم. يُنشأ حساب العامل تلقائياً.'),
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
      if (fresh && c.mounted && find(s.workers, r['worker']) != null)
        profile(c, s, r['worker'], 2);
    },
  );
}

void profile(BuildContext c, Session s, String id, [int tab = 0]) {
  if (find(s.workers, id) == null) {
    message(c, 'تم الحفظ. حدّث القائمة لفتح الملف');
    return;
  }
  page(c, find(s.workers, id)!['name'], (x, set) {
    final w = find(s.workers, id);
    if (w == null)
      return [empty('لم يعد هذا العامل متاحاً في المشروع المختار')];
    return [
      hero(
        s,
        w['balance'] < 0
            ? 'سلفة عليه'
            : w['balance'] == 0
            ? 'الحساب متوازن'
            : 'باقي له',
        'identification_card',
        w['balance'],
        [('أجور الفترة', w['earned']), ('استلم خلال الفترة', w['received'])],
        'عرض كشف الحساب',
        () => report(x, s, id),
        personName: w['name'],
        avatar: workerAvatar(w, 60),
        hint: w['pending'] > 0 ? 'غير مكتمل' : null,
      ),
      small,
      Row(
        children: [
          actionCard(
            'سجّل يومية',
            'clipboard',
            () => attendance(x, s, worker: id),
          ),
          actionCard(
            'ادفع',
            'money_bag',
            () => payment(x, s, worker: id),
            color: green,
          ),
          actionCard(
            'سلفة',
            'receipt',
            () => payment(x, s, worker: id, advance: true),
            color: amber,
          ),
        ],
      ),
      periods(x, s),
      choices(
        ['اليوميات', 'الحساب', 'الإعدادات'],
        tab,
        (i) => set(() => tab = i),
      ),
      gap,
      if (tab == 0) ...[
        daySummary(w),
        section(
          'سجل اليوميات',
          action: badge(
            w['day'] == null
                ? 'اليوم غير مسجّل'
                : dayState(w['day']?['state']) == 'يومية سابقة'
                ? 'اليوم مسجّل'
                : "اليوم ${dayState(w['day']?['state'])}",
            w['day'] == null ? amber : teal,
          ),
        ),
        if (!rows(w['history']).any((e) => e['kind'] == 'attendance'))
          panel([empty('لا توجد يوميات في هذه الفترة')]),
        for (final e in rows(
          w['history'],
        ).where((e) => e['kind'] == 'attendance'))
          movement(x, s, e, tap: () => inspect(x, s, e)),
      ],
      if (tab == 1) ...statement(x, s, w, tap: (e) => inspect(x, s, e)),
      if (tab == 2) ...[
        panel([
          section('دخول تطبيق العامل', image: 'locked_with_key'),
          infoLine(
            'حالة الحساب',
            w['access'],
            icon: Icons.verified_user_outlined,
            color: teal,
          ),
          if (w['username'] != null) ...[
            infoLine(
              'اسم المستخدم',
              isolate(w['username']),
              icon: Icons.person_outline_rounded,
            ),
            if (w['issued'] != null)
              infoLine('تاريخ الإصدار', isolate(stamp(w['issued']))),
          ],
          gap,
          if (s.data['supervisor'] != true) ...[
            if (demo)
              button('دخول تجريبي', () => access(x, s, w))
            else
              ...accessControls(x, s, w, worker: true),
          ],
        ]),
        gap,
        panel([
          workerIdentity(w),
          if (w['phone']?.isNotEmpty == true)
            infoLine('الهاتف', isolate(w['phone']), icon: Icons.phone_outlined),
          if (w['start'] != null)
            infoLine(
              'بدء العمل',
              isolate(dateDisplay(w['start'])),
              icon: Icons.calendar_today_outlined,
            ),
          const Divider(),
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
                phoneControl(f),
                f.input('specialty', 'الاختصاص'),
              ],
              (f) => {...f.v, 'worker': id},
              initial: {
                for (final k in ['name', 'phone', 'specialty']) k: w[k],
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
        ]),
        gap,
        panel([
          section('شروط الأجر', image: 'money_bag'),
          for (final t in rows(w['rates']).reversed) ...[
            infoLine(
              'من ${isolate(dateDisplay(t['date']))}',
              s.cash(t['day']),
              color: teal,
              highlight: true,
            ),
            infoLine(
              'مدة الدوام',
              isolate(clock(t['standard'])),
              icon: Icons.schedule_rounded,
            ),
            if (t['extra'] != null)
              infoLine(
                t['factor'] == true ? 'معامل الإضافي' : 'ساعة إضافية',
                t['factor'] == true ? "${t['extra']}٪" : s.cash(t['extra']),
                icon: Icons.more_time_rounded,
              ),
            small,
          ],
          button('تغيير اليومية', () => newWorker(x, s, w: w), outline: true),
        ]),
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
  // The day snapshot is independent of the currently selected reporting period.
  String selected = date ?? s.today;
  RowData? snapshot;
  bool loading = true;
  String? loadError;
  final existing = <String, RowData>{};
  final initial = <String, dynamic>{'date': selected};
  bool loaded = false;
  Future<void> fetch(Draft f) async {
    final d = f.date;
    f.set(() {
      loading = true;
      loadError = null;
      selected = d;
      existing.clear();
      snapshot = null;
      for (final w in people) {
        final k = w['id'];
        for (final field in [
          k,
          'm$k',
          'e$k',
          'note$k',
          'changed$k',
          'extra$k',
          'notes$k',
        ]) {
          f.v.remove(field);
          if (f.controllers[field] != null) f.controllers[field]!.text = '';
        }
      }
    });
    try {
      final data = await s.read(start: d, end: d);
      if (!f.c.mounted || f.date != d) return;
      f.set(() {
        snapshot = data;
        for (final w in rows(data['workers'])) {
          final k = w['id'] as String;
          final entry = rows(w['history'])
              .where((e) => e['kind'] == 'attendance' && e['date'] == d)
              .firstOrNull;
          if (entry != null) {
            existing[k] = entry;
            f.v[k] = entry['state'];
            f.v['m$k'] = entry['minutes'];
            f.v['e$k'] = entry['overtime'];
            f.v['note$k'] = entry['note'] ?? '';
            for (final field in ['m$k', 'e$k', 'note$k']) {
              if (f.controllers[field] != null)
                f.controllers[field]!.text = f.v[field].toString();
            }
          }
        }
        loading = false;
      });
    } catch (e) {
      if (f.c.mounted && f.date == d)
        f.set(() {
          loading = false;
          loadError = e.toString();
        });
    }
  }

  List<RowData> changes(Draft f) {
    final rows = <RowData>[];
    for (final w in people) {
      final k = w['id'] as String;
      final state = f.v[k], old = existing[k];
      if ((w['start'] != null && f.date.compareTo(w['start']) < 0) ||
          !attendanceMarks.contains(state) ||
          old != null &&
              f.v['changed$k'] != true &&
              f.n('m$k') == old['minutes'] &&
              f.n('e$k') == old['overtime'] &&
              f.text('note$k') == (old['note'] ?? ''))
        continue;
      final terms = effective(w['rates'], f.date);
      if (terms == null)
        throw 'لا توجد شروط أجر سارية للعامل ${w['name']} في هذا التاريخ';
      final regular = f.n('m$k'), extra = f.n('e$k');
      if (state == 'ساعات' &&
          (regular < 1 || regular > (terms['standard'] as int)))
        throw 'أدخل دقائق صحيحة للعامل ${w['name']}';
      if (extra < 0 || extra > 1440) throw 'راجع الإضافي للعامل ${w['name']}';
      if (old?['split'] == true)
        throw 'يومية ${w['name']} موزعة على مشاريع. افتح تفاصيلها قبل تصحيحها';
      rows.add({
        'worker': k,
        'state': state,
        'minutes': regular,
        'overtime': state == 'غياب' ? 0 : extra,
        'confirmExtra': true,
        'segments': <RowData>[],
        'location': '',
        'note': f.text('note$k'),
        if (old != null) 'replace': old['id'],
        if (old != null)
          'reason': f.text('reason').trim().isEmpty
              ? 'تصحيح اليومية'
              : f.text('reason'),
      });
    }
    return rows;
  }

  bool eligible(RowData w, String d) =>
      w['start'] == null || d.compareTo(w['start']) >= 0;
  List<String> missing(Draft f) => [
    for (final w in people)
      if (eligible(w, f.date) &&
          existing[w['id']] == null &&
          !attendanceMarks.contains(f.v[w['id']]))
        w['name'] as String,
  ];
  String summary(Draft f) =>
      'تسجيل ${changes(f).length} عامل • ${dailyDate(f.date)}';
  edit(
    c,
    s,
    'يوميات العمال',
    'saveAttendanceBatch',
    (f) {
      if (!loaded) {
        loaded = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (f.c.mounted) fetch(f);
        });
      }
      return [
        panel([
          f.day('date', 'تاريخ اليومية', () => fetch(f)),
          sub(dailyDate(f.date), teal),
        ]),
        if (loading) ...[
          gap,
          const LinearProgressIndicator(),
          sub('جارٍ تحميل يوميات هذا التاريخ'),
        ],
        if (loadError != null) ...[
          sub(loadError!, red),
          button('إعادة المحاولة', () => fetch(f), outline: true),
        ],
        if (!loading && loadError == null && snapshot != null) ...[
          section('العمال', action: badge('${people.length} عامل')),
          for (final w in people)
            Builder(
              builder: (_) {
                final k = w['id'] as String;
                final state = f.v[k], old = existing[k];
                final term = effective(w['rates'], f.date);
                final eligibleNow = eligible(w, f.date);
                void choose(String value) {
                  f.set(() {
                    f.dirty = true;
                    f.v[k] = value;
                    f.v['changed$k'] = true;
                  });
                }

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: panel([
                    workerIdentity(
                      w,
                      trailing: badge(
                        !eligibleNow
                            ? 'قبل التعيين'
                            : old != null
                            ? 'محفوظ'
                            : state == null
                            ? 'لم يسجّل'
                            : 'جاهز',
                        old != null
                            ? green
                            : state == null
                            ? amber
                            : teal,
                      ),
                    ),
                    if (eligibleNow) ...[
                      small,
                      choices(
                        attendanceMarks,
                        state == null ? -1 : attendanceMarks.indexOf(state),
                        (i) => choose(attendanceMarks[i]),
                      ),
                      if (state == 'ساعات')
                        f.input('m$k', 'دقائق العمل', numeric: true),
                      if (state != null &&
                          state != 'غياب' &&
                          attendanceMarks.contains(state)) ...[
                        if (term != null)
                          sub('أجر اليوم الكامل ${s.cash(term['day'])}'),
                        if (f.v['extra$k'] == true || f.n('e$k') > 0)
                          f.input('e$k', 'دقائق إضافية', numeric: true)
                        else
                          link('+ وقت إضافي', () => f.put('extra$k', true)),
                      ],
                      if (state != null) ...[
                        if (old != null && f.v['changed$k'] != true)
                          sub('المبلغ المسجّل ${s.cash(old['amount'])}', green),
                        if (f.v['notes$k'] == true ||
                            f.text('note$k').isNotEmpty)
                          f.input('note$k', 'ملاحظة')
                        else
                          link('إضافة ملاحظة', () => f.put('notes$k', true)),
                      ],
                      if (old != null && state != old['state'])
                        sub('سيتم تصحيح اليومية السابقة', amber),
                    ],
                  ]),
                );
              },
            ),
          if (missing(f).isNotEmpty)
            panel([sub('لم تسجّل ${missing(f).join('، ')}', amber)]),
        ],
      ];
    },
    (f) {
      if (loading || loadError != null || snapshot == null)
        throw 'انتظر تحميل اليوميات';
      if (f.date.compareTo(s.today) > 0) throw 'اختر اليوم أو تاريخاً سابقاً';
      if (missing(f).isNotEmpty) throw 'لم تسجّل ' + missing(f).join('، ');
      final list = changes(f);
      if (list.isEmpty)
        throw missing(f).isNotEmpty
            ? 'لم تسجّل ${missing(f).join('، ')}'
            : 'جميع اليوميات محفوظة لهذا التاريخ';
      return {'rows': list};
    },
    initial: initial,
    review: summary,
    reviewCard: (f) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        sub(dailyDate(f.date)),
        small,
        for (final row in changes(f))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: panel([
              workerIdentity(
                find(people, row['worker'])!,
                trailing: badge(row['state'], teal),
              ),
              if (row['overtime'] > 0) sub('إضافي ${row['overtime']} دقيقة'),
              if (effective(find(people, row['worker'])!['rates'], f.date)
                  case final t?)
                sub(
                  'الأجر المتوقع ${s.cash(row['state'] == 'غياب' ? 0 : estimate(t, row['state'] == 'ساعات' ? row['minutes'] : t['standard'], row['overtime'], half: row['state'] == 'نصف'))}',
                  green,
                ),
            ]),
          ),
        if (missing(f).isNotEmpty)
          sub('لن تُحفظ يوميات: ${missing(f).join('، ')}', amber),
      ],
    ),
    done: (_) {
      if (c.mounted) attendanceSaved(c, s, people, selected);
    },
  );
}

void attendanceSaved(
  BuildContext c,
  Session s,
  List<RowData> people,
  String day,
) {
  final result = s.read(start: day, end: day);
  page(
    c,
    'اليوميات المحفوظة',
    (x, _) => [
      panel([
        section(dailyDate(day), image: 'spiral_calendar'),
        sub(s.project['name']),
      ]),
      gap,
      FutureBuilder<RowData>(
        future: result,
        builder: (x, snap) {
          if (snap.hasError) return sub('تعذر تحميل اليوميات المحفوظة', red);
          if (!snap.hasData) return const LinearProgressIndicator();
          final workers = rows(snap.data!['workers']);
          return Column(
            children: [
              for (final w in people)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: panel([
                    workerIdentity(
                      w,
                      trailing: badge(
                        dayState(
                          rows(find(workers, w['id'])?['history'])
                              .where(
                                (e) =>
                                    e['kind'] == 'attendance' &&
                                    e['date'] == day,
                              )
                              .firstOrNull?['state'],
                        ),
                      ),
                    ),
                    for (final e
                        in rows(find(workers, w['id'])?['history']).where(
                          (e) => e['kind'] == 'attendance' && e['date'] == day,
                        ))
                      movement(x, s, e, tap: () => inspect(x, s, e)),
                  ]),
                ),
            ],
          );
        },
      ),
      button('رجوع', () => Navigator.pop(x), outline: true),
    ],
    session: s,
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
      onTap: clicked(run),
      child: InkWell(
        enableFeedback: false,
        onTap: clicked(run),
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
                    : attendanceMarks.contains(e['state']) &&
                          marks.contains(e['state'])
                    ? symbols[marks.indexOf(e['state'])]
                    : 'سابق',
                () => e == null
                    ? attendance(c, s, date: d, worker: w['id'])
                    : inspect(c, s, e),
                width: dayWidth,
                today: d == s.today,
                semantics:
                    "${w['name']} ${pretty(d)} ${dayState(e?['state'])} إضافي ${e?['overtime'] ?? 0} دقيقة",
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
        sub('X كامل • / نصف • س ساعات • غ غياب • — غير مسجّل'),
      ],
    );
  }
}
