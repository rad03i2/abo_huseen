part of 'main.dart';

List<Widget> teamPage(
  BuildContext c,
  Session s,
  int filter,
  TextEditingController search,
  ValueChanged<int> select,
  VoidCallback update,
) {
  final term = searchKey(search.text);
  final list = s.workers.where((w) {
    final int balance = w['totalBalance'] ?? w['balance'];
    if ((filter == 5) != (w['archived'] == true) ||
        !searchKey("${w['name']} ${w['code']} ${w['phone']}").contains(term))
      return false;
    final registered = w['day'] != null || s.savedDay(w['id'], s.today) != null;
    return switch (filter) {
      1 => registered,
      2 => !registered,
      3 => balance > 0,
      4 => balance < 0,
      _ => true,
    };
  }).toList();
  return [
    title('العمال'),
    small,
    TextField(
      controller: search,
      onChanged: (_) => update(),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'بحث بالاسم أو الرمز أو الهاتف',
        hintStyle: font(14, FontWeight.w500, muted),
        prefixIcon: const Icon(Icons.search_rounded, color: teal),
        filled: true,
        fillColor: Colors.white,
        enabledBorder: OutlineInputBorder(
          borderRadius: radius(18),
          borderSide: const BorderSide(color: line),
        ),
        suffixIcon: search.text.isEmpty
            ? null
            : iconButton('مسح البحث', Icons.close_rounded, () {
                search.clear();
                update();
              }),
      ),
    ),
    small,
    choices(
      [
        'الكل',
        'سجّل اليوم',
        'لم يسجّل اليوم',
        'له مستحقات',
        'عليه سلفة',
        'مؤرشف',
      ],
      filter,
      select,
    ),
    small,
    if (list.isEmpty) empty('لا يوجد عامل مطابق'),
    for (final w in list) person(c, s, w, current: true),
  ];
}

Widget person(BuildContext c, Session s, RowData w, {bool current = false}) {
  final int b = current ? w['totalBalance'] ?? w['balance'] : w['balance'];
  final color = b < 0 ? amber : green;
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: radius(19),
        side: const BorderSide(color: line),
      ),
      child: InkWell(
        enableFeedback: false,
        onTap: clicked(() => profile(c, s, w['id'])),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          child: Row(
            children: [
              ClipOval(child: workerAvatar(w, 46)),
              const SizedBox(width: 11),
              Expanded(
                flex: 6,
                child: Text(w['name'], style: font(16, FontWeight.w700)),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      b < 0 ? 'عليه سلفة' : 'باقي له',
                      style: font(12, FontWeight.w500, muted),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        s.cash(b.abs()),
                        style: font(19, FontWeight.w700, color),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _workerOverview(BuildContext c, Session s, RowData w) {
  final int b = w['balance'];
  const light = Color(0xffc0e7df);
  Widget amount(String label, dynamic value) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: font(13, FontWeight.w500, light)),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            s.cash(value),
            style: font(17, FontWeight.w700, Colors.white),
          ),
        ),
      ],
    ),
  );
  return Container(
    padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
    decoration: BoxDecoration(
      borderRadius: radius(26),
      gradient: const LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [Color(0xff006e69), Color(0xff07383f)],
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x14004546),
          offset: Offset(0, 6),
          blurRadius: 16,
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            CircleAvatar(
              backgroundColor: Colors.white,
              radius: 30,
              child: ClipOval(child: workerAvatar(w, 56)),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    w['name'],
                    style: font(20, FontWeight.w700, Colors.white),
                  ),
                  Text(
                    s.project['name'] ?? '',
                    style: font(13, FontWeight.w500, light),
                  ),
                ],
              ),
            ),
          ],
        ),
        gap,
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(
              b < 0
                  ? 'سلفة عليه'
                  : b == 0
                  ? 'الحساب متوازن'
                  : 'باقي له',
              style: font(15, FontWeight.w600, light),
            ),
            Text(
              'لغاية ${isolate(dateDisplay(s.to))}',
              style: font(12, FontWeight.w500, light),
            ),
            if (w['pending'] > 0) badge('أجر غير مكتمل', amber),
          ],
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              s.cash(b.abs()),
              style: font(
                32,
                FontWeight.w700,
                b < 0 ? const Color(0xffffdbab) : Colors.white,
              ),
            ),
          ),
        ),
        const Divider(color: Color(0x36ffffff), height: 24),
        Row(
          children: [
            amount('أجور الفترة', w['earned']),
            Container(
              height: 38,
              width: 1,
              color: const Color(0x36ffffff),
              margin: const EdgeInsets.symmetric(horizontal: 12),
            ),
            amount('استلم خلال الفترة', w['received']),
          ],
        ),
        gap,
        Material(
          color: const Color(0x20ffffff),
          borderRadius: radius(15),
          child: InkWell(
            enableFeedback: false,
            borderRadius: radius(15),
            onTap: clicked(() => report(c, s, w['id'])),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Row(
                children: [
                  const Icon(
                    Icons.receipt_long_outlined,
                    size: 20,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'عرض كشف الحساب',
                      style: font(15, FontWeight.w600, Colors.white),
                    ),
                  ),
                  const Icon(Icons.chevron_left_rounded, color: Colors.white),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

Widget _shortcut(String label, String image, Color color, VoidCallback run) =>
    Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: radius(19),
            side: const BorderSide(color: line),
          ),
          child: InkWell(
            enableFeedback: false,
            onTap: clicked(run),
            borderRadius: radius(19),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 3),
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 21,
                    backgroundColor: color.withValues(alpha: .08),
                    child: art(image, 29),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: font(14, FontWeight.w700, color),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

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
    final day = s.savedDay(id, s.today) ?? w['day'];
    return [
      _workerOverview(x, s, w),
      if (s.pendingWork.any(
        (q) =>
            q['project'] == s.project['id'] &&
            (q['args']['worker'] == id ||
                rows(q['args']['rows']).any((r) => r['worker'] == id)),
      ))
        link('حركات بانتظار المزامنة', () => pendingPage(x, s)),
      small,
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _shortcut(
            'سجّل يومية',
            'clipboard',
            teal,
            () => attendance(x, s, worker: id),
          ),
          _shortcut(
            'ادفع',
            'money_bag',
            green,
            () => payment(x, s, worker: id),
          ),
          _shortcut(
            'سلفة',
            'receipt',
            amber,
            () => payment(x, s, worker: id, advance: true),
          ),
        ],
      ),
      small,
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
            day == null
                ? 'اليوم غير مسجّل'
                : dayState(day?['state']) == 'يومية سابقة'
                ? 'اليوم مسجّل'
                : "اليوم ${dayState(day?['state'])}",
            day == null ? amber : teal,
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
      final data = await s.attendanceView(d);
      if (!f.c.mounted || f.date != d) return;
      f.set(() {
        snapshot = data;
        for (final w in rows(data['workers'])) {
          final k = w['id'] as String;
          final entry =
              s.savedDay(k, d) ??
              rows(w['history'])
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
  final result = s.attendanceView(day);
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
