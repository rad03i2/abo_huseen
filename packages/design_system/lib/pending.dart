part of 'design_system.dart';

Widget syncStrip(BuildContext c, Session s) {
  final n = s.pendingWork.length;
  final issue = s.syncProblem.isNotEmpty || s.storageProblem;
  final color = issue ? amber : teal;
  final label = s.storageProblem
      ? 'تعذّر حفظ نسخة محلية'
      : issue
      ? 'حركة تحتاج مراجعتك'
      : s.syncing
      ? 'جارٍ رفع المحفوظات'
      : s.offline
      ? 'دون إنترنت'
      : 'بانتظار المزامنة';
  return Material(
    color: color.withValues(alpha: .08),
    child: InkWell(
      onTap: clicked(() => pendingPage(c, s)),
      enableFeedback: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        child: Row(
          children: [
            Icon(
              issue
                  ? Icons.warning_amber_rounded
                  : s.offline
                  ? Icons.cloud_off_outlined
                  : Icons.cloud_upload_outlined,
              color: color,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                n > 0 ? '$label  •  $n على الهاتف' : label,
                style: font(14, FontWeight.w600, color),
              ),
            ),
            Text('التفاصيل', style: font(13, FontWeight.w700, color)),
          ],
        ),
      ),
    ),
  );
}

void pendingPage(BuildContext c, Session s) {
  page(c, 'المزامنة', (x, _) {
    final queue = s.pendingWork;
    Future<void> decide(bool send) async {
      if (queue.isEmpty || s.syncing) return;
      final ok = await confirm(
        x,
        send ? 'اعتماد الحركة بعد المراجعة؟' : 'حذف الحركة من الهاتف؟',
        send
            ? 'راجع أحدث حساب قبل إعادة الإرسال. سيتم استخدام آخر نسخة للمشروع.'
            : 'سيُحذف هذا الطلب المحلي فقط ولا يمكن التراجع.',
      );
      if (!ok ||
          !x.mounted ||
          s.pendingWork.isEmpty ||
          s.pendingWork.first['key'] != queue.first['key'])
        return;
      try {
        await s.resolvePending(resubmit: send);
      } catch (e) {
        if (x.mounted) message(x, e.toString());
      }
    }

    Widget item(RowData q) {
      final args = q['args'] as RowData;
      final here = q['project'] == s.project['id'];
      final worker = here ? find(s.workers, args['worker'] ?? '') : null;
      final names = [
        if (worker != null) worker['name'],
        if (here && args['name'] != null) args['name'],
        if (here)
          for (final r in rows(args['rows']))
            if (find(s.workers, r['worker'] ?? '') != null)
              "${find(s.workers, r['worker'])!['name']} · ${r['state'] ?? ''}",
      ];
      return panel([
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            strong(offlineActions[q['action']] ?? 'حركة'),
            badge(isolate(dateDisplay(q['date']))),
          ],
        ),
        small,
        sub(here ? s.project['name'] ?? 'المشروع الحالي' : 'مشروع آخر'),
        if (names.isNotEmpty)
          Text(names.join('، '), style: font(15, FontWeight.w600)),
        if (here && number(args['amount']) != null)
          strong(s.cash(number(args['amount']))),
        if (here && q['action'] == 'chatSend') sub(args['message']),
        if (q == queue.first && s.syncProblem.isNotEmpty) ...[
          const Divider(),
          sub(s.syncProblem, red),
          small,
          if (!s.offline && here)
            button(
              'راجعت الحساب • أعد الإرسال',
              s.syncing ? null : () => decide(true),
            ),
          link('حذف من الهاتف', () => decide(false)),
        ],
      ]);
    }

    return [
      if (s.storageProblem)
        sub('تحقق من مساحة الهاتف. الحفظ دون اتصال غير متاح حالياً.', red),
      if (s.updated.isNotEmpty) sub('آخر تحديث  ${isolate(s.updated)}'),
      small,
      sub(
        queue.isEmpty
            ? 'لا توجد حركات بانتظار الإرسال'
            : 'تُرفع الحركات تلقائياً عند الاتصال. الأرصدة المعروضة تشمل ما اعتُمد على الخادم فقط.',
      ),
      gap,
      button(
        s.syncing ? 'جارٍ المزامنة…' : 'مزامنة الآن',
        s.syncing ? null : s.retry,
        outline: true,
      ),
      gap,
      for (final q in queue) ...[item(q), small],
    ];
  }, session: s);
}
