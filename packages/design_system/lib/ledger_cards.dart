part of 'design_system.dart';

const ocean = Color(0xff123f49),
    jade = Color(0xff087e73),
    mist = Color(0xffedf6f4),
    bronze = Color(0xffac5b0c),
    azure = Color(0xff305f99),
    lilac = Color(0xff6b5597);

Widget amountText(
  String value, {
  double size = 18,
  Color color = ink,
  bool center = false,
}) => Align(
  alignment: center ? Alignment.center : AlignmentDirectional.centerStart,
  child: FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(value, maxLines: 1, style: font(size, FontWeight.w700, color)),
  ),
);

Widget symbolTile(IconData icon, Color color, {double size = 36}) => Container(
  width: size,
  height: size,
  alignment: Alignment.center,
  decoration: BoxDecoration(
    color: color.withValues(alpha: .095),
    borderRadius: radius(size * .33),
  ),
  child: Icon(icon, color: color, size: size * .56),
);

Widget softBox(List<Widget> children, {Color color = mist, double pad = 13}) =>
    Container(
      width: double.infinity,
      padding: EdgeInsets.all(pad),
      decoration: BoxDecoration(color: color, borderRadius: radius(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );

Widget infoLine(
  String label,
  String value, {
  IconData? icon,
  Color color = ink,
  bool highlight = false,
}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 6),
  child: LayoutBuilder(
    builder: (c, b) {
      final compact =
          b.maxWidth < 235 || MediaQuery.textScalerOf(c).scale(14) > 19;
      final key = Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: highlight ? color : muted),
            const SizedBox(width: 7),
          ],
          Flexible(
            child: Text(
              label,
              style: font(14, FontWeight.w500, highlight ? color : muted),
            ),
          ),
        ],
      );
      final val = Text(
        value,
        style: font(highlight ? 18 : 15, FontWeight.w600, color),
        textAlign: compact ? TextAlign.start : TextAlign.end,
      );
      return compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [key, val],
            )
          : Row(
              children: [
                Expanded(flex: 5, child: key),
                const SizedBox(width: 8),
                Flexible(
                  flex: 6,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: val,
                  ),
                ),
              ],
            );
    },
  ),
);

Widget twoUp(Widget first, Widget second, {double minWidth = 255}) =>
    LayoutBuilder(
      builder: (c, b) {
        if (b.maxWidth < minWidth ||
            MediaQuery.textScalerOf(c).scale(14) > 18.5) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, small, second],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 10),
            Expanded(child: second),
          ],
        );
      },
    );

Widget metricBox(String label, String value, Color color, {IconData? icon}) =>
    softBox(
      [
        Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(label, style: font(13, FontWeight.w500, color)),
            ),
          ],
        ),
        const SizedBox(height: 3),
        amountText(value, size: 20, color: color),
      ],
      color: color.withValues(alpha: .065),
      pad: 12,
    );

Widget daySummary(RowData worker) {
  final n = double.tryParse('${worker['equivalent']}');
  final equivalent = n == null
      ? '—'
      : n.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return twoUp(
    metricBox(
      'أيام الحضور',
      '${worker['present']}',
      teal,
      icon: Icons.event_available_rounded,
    ),
    metricBox('أيام مكافئة', equivalent, azure, icon: Icons.timelapse_rounded),
    minWidth: 245,
  );
}

Widget ledgerHero(
  Session s,
  String caption,
  String image,
  int amount,
  List<(String, dynamic)> stats,
  String action,
  VoidCallback run, {
  String? hint,
  Widget? avatar,
  bool total = false,
  String? personName,
}) {
  const pale = Color(0xffc8e4e1);
  Widget stat((String, dynamic) stat) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(stat.$1, style: font(13, FontWeight.w500, pale)),
      amountText(s.cash(stat.$2, unit: false), size: 18, color: Colors.white),
    ],
  );
  return Container(
    decoration: BoxDecoration(
      borderRadius: radius(24),
      gradient: const LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [Color(0xff0c3943), Color(0xff086760)],
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x19104447),
          blurRadius: 16,
          offset: Offset(0, 6),
        ),
      ],
    ),
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            avatar ??
                Container(
                  width: 49,
                  height: 49,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: .12),
                    borderRadius: radius(15),
                  ),
                  child: art(image, 38),
                ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (personName != null)
                    Text(
                      personName,
                      style: font(18, FontWeight.w700, Colors.white),
                    ),
                  Text(
                    caption,
                    style: font(
                      personName == null ? 17 : 14,
                      FontWeight.w600,
                      personName == null ? Colors.white : pale,
                    ),
                  ),
                  if (personName == null)
                    Text(
                      'لغاية ${isolate(dateDisplay(total ? s.today : s.to))}',
                      style: font(12, FontWeight.w400, pale),
                    ),
                ],
              ),
            ),
          ],
        ),
        small,
        amountText(s.cash(amount.abs()), size: 32, color: Colors.white),
        if (personName != null)
          Text(
            'لغاية ${isolate(dateDisplay(total ? s.today : s.to))}',
            style: font(12, FontWeight.w400, pale),
          ),
        if (hint != null)
          Text(hint, style: font(14, FontWeight.w500, const Color(0xffffdfa4))),
        const Divider(color: Color(0x38ffffff), height: 24),
        if (stats.length == 2)
          twoUp(stat(stats.first), stat(stats.last), minWidth: 240)
        else
          for (final field in stats) stat(field),
        const SizedBox(height: 14),
        Material(
          color: const Color(0x1cffffff),
          borderRadius: radius(14),
          child: InkWell(
            onTap: clicked(run),
            enableFeedback: false,
            borderRadius: radius(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              child: Row(
                children: [
                  const Icon(
                    Icons.receipt_long_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      action,
                      style: font(15, FontWeight.w600, Colors.white),
                    ),
                  ),
                  const Icon(
                    FluentIcons.chevron_left_24_regular,
                    color: Colors.white,
                    size: 17,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

Widget entryCard(
  BuildContext c,
  Session s,
  RowData e, {
  VoidCallback? tap,
  bool showName = false,
  bool showDate = true,
}) {
  final w = find(s.workers, e['worker']);
  final attendance = e['kind'] == 'attendance';
  final advance = e['kind'] == 'payment' && e['type'] == 'سلفة';
  final work = e['kind'] == 'work';
  final absent = attendance && e['state'] == 'غياب';
  final pending = e['pending'] == true;
  final int amount = e['value'] ?? e['amount'] ?? 0;
  final (symbol, color) = switch (e['kind']) {
    'attendance' when absent => (Icons.event_busy_outlined, red),
    'attendance' => (Icons.event_available_rounded, teal),
    'payment' when advance => (Icons.account_balance_wallet_outlined, bronze),
    'payment' || 'receipt' => (Icons.payments_outlined, green),
    'return' || 'refund' => (Icons.undo_rounded, azure),
    'work' || 'plan' => (Icons.apartment_rounded, azure),
    'allocation' => (Icons.call_split_rounded, lilac),
    _ => (Icons.receipt_long_outlined, muted),
  };
  final name = entryName(e, personal: !s.manager);
  final title = showName && w != null
      ? w['name'].toString()
      : attendance && showDate
      ? prettyDay(e['date'])
      : name;
  final tags = <Widget>[
    if (showName && w != null || attendance && showDate) badge(name, color),
    if (pending) badge('بانتظار التسعير', amber),
    if (attendance && (e['minutes'] ?? 0) > 0)
      timeTag(e['minutes'], 'دوام', muted),
    if (attendance && (e['overtime'] ?? 0) > 0)
      timeTag(e['overtime'], 'إضافي', bronze),
    if (work && !pending && e['remaining'] != null)
      badge(
        e['remaining'] == 0
            ? 'مدفوع بالكامل'
            : e['allocated'] > 0
            ? 'مدفوع جزئياً'
            : 'غير مدفوع',
        e['remaining'] == 0 ? green : amber,
      ),
  ];
  final cash = pending ? null : s.cash(amount.abs());
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: radius(19),
        side: const BorderSide(color: line),
      ),
      child: InkWell(
        onTap: clicked(tap ?? () => details(c, s, e)),
        borderRadius: radius(19),
        enableFeedback: false,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (showName && w != null)
                    workerAvatar(w, 41)
                  else if (work)
                    art(icons[e['cat']], 43)
                  else
                    symbolTile(symbol, color, size: 41),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: font(16, FontWeight.w600)),
                        if (showDate)
                          Text(
                            attendance && !(showName && w != null)
                                ? '(${isolate(dateDisplay(e['date']))})'
                                : dailyDate(e['date']),
                            style: font(12, FontWeight.w400, muted),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(
                    FluentIcons.chevron_left_24_regular,
                    size: 16,
                    color: muted,
                  ),
                ],
              ),
              if (tags.isNotEmpty) ...[
                small,
                Wrap(
                  spacing: 7,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: tags,
                ),
              ],
              if (cash != null) ...[
                const Divider(height: 20),
                twoUp(
                  amountText(cash, size: 17, color: color),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      e['balance'] != null
                          ? 'الرصيد ${s.cash(e['balance'], unit: false)}'
                          : work && e['remaining'] != null
                          ? 'باقي ${s.cash(e['remaining'], unit: false)}'
                          : 'سند ${e['version']}',
                      style: font(13, FontWeight.w500, muted),
                    ),
                  ),
                  minWidth: 235,
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

String prettyDay(String date) {
  final d = dt(date);
  return '${week[(d.weekday + 1) % 7]} ${d.day} ${monthNames[d.month - 1]}';
}

Widget timeTag(int minutes, String label, Color tone) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Icon(Icons.schedule_rounded, size: 15, color: tone),
    const SizedBox(width: 4),
    Flexible(
      child: Text(
        '$label ${isolate(clock(minutes))}',
        style: font(13, FontWeight.w500, tone),
      ),
    ),
  ],
);

Widget shiftBreakdown(Session s, RowData e) {
  final t = e['terms'];
  return panel([
    section('تفاصيل الدوام', image: 'alarm_clock'),
    infoLine(
      'أجر اليوم الكامل',
      s.cash(t['day']),
      icon: Icons.payments_outlined,
    ),
    infoLine(
      'الدوام العادي',
      '${isolate(clock(e['minutes']))} من ${isolate(clock(t['standard']))}',
      icon: Icons.schedule_rounded,
    ),
    infoLine(
      'الأجر العادي',
      s.cash(e['regular']),
      color: teal,
      highlight: true,
    ),
    if (e['overtime'] > 0) ...[
      const Divider(),
      infoLine(
        'الإضافي',
        isolate(clock(e['overtime'])),
        icon: Icons.more_time_rounded,
      ),
      infoLine(
        t['factor'] ? 'معامل الإضافي' : 'سعر الساعة',
        t['factor'] ? '${t['extra'] ?? '—'}٪' : s.cash(t['extra']),
      ),
      infoLine(
        'أجر الإضافي',
        s.cash(e['extra']),
        color: bronze,
        highlight: true,
      ),
    ],
    for (final seg in rows(e['segments'])) ...[
      const Divider(),
      infoLine(
        'الفترة',
        '${isolate(clock(seg['start']))} – ${isolate(clock(seg['end']))}',
        icon: Icons.schedule_rounded,
      ),
      infoLine(
        'الاستراحة',
        '${seg['pause']} دقيقة',
        icon: Icons.coffee_outlined,
      ),
    ],
    if (e['replaces'] != null) badge('تم تصحيح هذه اليومية'),
  ]);
}

/// Compact numeric cells at phone sizes, labelled rows at larger font scales.
Widget quantityStrip(List<(String, int, Color)> items) => LayoutBuilder(
  builder: (c, b) {
    final stacked =
        b.maxWidth < 228 || MediaQuery.textScalerOf(c).scale(14) > 18;
    if (stacked)
      return softBox([
        for (final x in items)
          infoLine(x.$1, '${x.$2}', color: x.$3, highlight: true),
      ], color: bg);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(color: bg, borderRadius: radius(16)),
      child: Row(
        children: [
          for (final (i, x) in items.indexed) ...[
            if (i > 0)
              const SizedBox(
                height: 37,
                child: VerticalDivider(color: Color(0xffd7e0e3), width: 1),
              ),
            Expanded(
              child: Column(
                children: [
                  Text(
                    x.$1,
                    style: font(13, FontWeight.w500, muted),
                    textAlign: TextAlign.center,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: amountText(
                      '${x.$2}',
                      size: 22,
                      color: x.$3,
                      center: true,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  },
);
