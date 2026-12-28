part of 'design_system.dart';

const _logNames = {
  ...offlineActions,
  'createProject': 'إنشاء المشروع',
  'settings': 'إعدادات المشروع',
  'archiveProject': 'أرشفة المشروع',
  'setRates': 'تحديث الأسعار',
  'calendar': 'جدول الدوام',
  'setAllowance': 'تعديل الرصيد',
  'archiveWorker': 'أرشفة عامل',
  'assign': 'إضافة عامل للمشروع',
  'reverseEntry': 'عكس حركة',
  'opening': 'رصيد افتتاحي',
  'expandOpening': 'تفصيل الرصيد الافتتاحي',
  'closePeriod': 'إقفال الفترة',
  'reopen': 'إعادة فتح الفترة',
  'undoAllocation': 'إلغاء التوزيع',
  'issueWorker': 'إصدار بيانات الدخول',
  'createWorkerAccess': 'إنشاء حساب',
  'reissueActivation': 'تجديد الحساب',
  'disableAccess': 'تعطيل حساب',
  'setAccess': 'تعديل حالة الحساب',
  'newSupervisor': 'إضافة مشرف',
  'portrait': 'تغيير الصورة',
};

void openReceipts(BuildContext c, Session s) {
  final project = s.project['id'];
  final older = <RowData>[];
  bool loading = false;
  bool? more;
  page(c, 'سجل الحركات', (x, set) {
    if (!s.active || s.project['id'] != project)
      return [empty('تغيّر المشروع أو الحساب')];
    final first = s.data['receiptLog'];
    final byVersion = {
      for (final e in [...older, ...rows(first?['items'])])
        e['version'] as int: e,
    };
    final all = byVersion.values.toList()
      ..sort((a, b) => b['version'].compareTo(a['version']));
    Future<void> earlier() async {
      if (loading || all.isEmpty) return;
      set(() => loading = true);
      try {
        final next = await s.call({
          'action': 'read',
          'project': project,
          'withLog': true,
          'logBefore': all.last['version'],
          'from': s.today,
          'to': s.today,
        });
        if (!x.mounted ||
            s.project['id'] != project ||
            next['project']?['id'] != project)
          return;
        older.addAll(rows(next['receiptLog']?['items']));
        more = next['receiptLog']?['more'] == true;
      } catch (_) {
        if (x.mounted) message(x, 'اتصل بالإنترنت لتحميل الحركات الأقدم');
      } finally {
        if (x.mounted) set(() => loading = false);
      }
    }

    return [
      if (s.pendingWork.any((q) => q['project'] == project))
        link('حركات بانتظار المزامنة', () => pendingPage(x, s)),
      if (all.isEmpty)
        empty(
          first == null
              ? 'اتصل بالإنترنت لتحديث السجل'
              : 'لا توجد حركات في المشروع',
        ),
      for (final (i, r) in all.indexed)
        _receiptCard(x, s, r, i == 0 || _inboxDay(all[i - 1]) != _inboxDay(r)),
      if (all.isNotEmpty && (more ?? first?['more'] == true))
        button(
          loading ? 'جارٍ التحميل…' : 'تحميل الأقدم',
          loading ? null : earlier,
          outline: true,
        ),
    ];
  }, session: s);
}

Widget _receiptCard(BuildContext c, Session s, RowData r, bool day) {
  final lines = rows(r['lines']);
  final first = lines.firstOrNull;
  final w = find(s.workers, r['worker']);
  final title = first?['kind'] == 'payment'
      ? (first?['type'] == 'سلفة' ? 'سلفة' : 'دفعة للعامل')
      : _logNames[r['action']] ?? 'حركة';
  String describe(RowData line) {
    final person = find(s.workers, line['worker']);
    final category = line['cat'];
    return [
      if (person != null) person['name'],
      if (line['state'] != null) dayState(line['state']),
      if (category is int && category >= 0 && category < cats.length)
        cats[category],
      if (line['qty'] != null) 'الكمية ${line['qty']}',
      if (line['pending'] == true)
        'بانتظار التسعير'
      else if (line['amount'] != null)
        s.cash(line['amount'].abs()),
      if (line['void'] == true) 'مُلغاة',
    ].join('  •  ');
  }

  final info = {
    'title': '$title  ·  سند ${r['version']}',
    'created': r['created'],
    'kind': first?['kind'],
    if (lines.length < 2) 'worker': r['worker'],
    'body': lines.length > 1
        ? '${lines.length} بنود  •  ${s.project['name']}'
        : first != null
        ? describe(first)
        : w?['name'] ?? s.project['name'],
  };
  return _inboxCard(
    c,
    s,
    info,
    day,
    open: () => page(
      c,
      info['title'],
      (x, _) => [
        panel([
          section(s.project['name'], image: 'receipt'),
          infoLine('تاريخ الحركة', isolate(dateDisplay(r['date']))),
          infoLine('وقت التسجيل', isolate(stamp(r['created']))),
          if (w != null && lines.isEmpty) workerIdentity(w),
        ]),
        for (final line in lines) ...[
          small,
          panel([
            strong(describe(line)),
            if (line['date'] != null && line['date'] != r['date'])
              sub(isolate(dateDisplay(line['date']))),
            if (!s.hidden)
              for (final entry in {
                'method': 'طريقة الدفع',
                'reference': 'المرجع',
                'note': 'الملاحظة',
              }.entries)
                if (line[entry.key]?.isNotEmpty == true)
                  infoLine(entry.value, line[entry.key]),
          ]),
        ],
      ],
      session: s,
    ),
  );
}
