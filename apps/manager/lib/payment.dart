part of 'main.dart';

class MoneyInput extends TextInputFormatter {
  const MoneyInput();
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue value,
  ) {
    final digitsOnly = RegExp(r'[^0-9]');
    final raw = digits(value.text).replaceAll(digitsOnly, '');
    if (raw.isEmpty) return TextEditingValue.empty;
    if (raw.length > 15) return oldValue;
    final formatted = format(int.parse(raw));
    final cut = value.selection.extentOffset.clamp(0, value.text.length);
    final after = digits(
      value.text.substring(cut),
    ).replaceAll(digitsOnly, '').length;
    var cursor = formatted.length;
    for (var n = after; n > 0 && cursor > 0;) {
      if (formatted[--cursor] != ',') n--;
    }
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: cursor),
    );
  }
}

Widget pickWorker(Draft f, {bool fixed = false}) {
  final chosen = find(f.s.workers, f.v['worker']);
  Future<void> choose() async {
    FocusManager.instance.primaryFocus?.unfocus();
    var term = '';
    final id = await showModalBottomSheet<String>(
      context: f.c,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (x) => StatefulBuilder(
        builder: (x, set) {
          final matches = f.s.workers
              .where((w) => searchKey(w['name']).contains(term))
              .toList();
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(x).bottom),
            child: SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(x).height * .7,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    strong('اختيار العامل'),
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: TextField(
                        onChanged: (v) => set(() => term = searchKey(v)),
                        decoration: const InputDecoration(
                          hintText: 'ابحث بالاسم',
                          prefixIcon: Icon(Icons.search_rounded),
                        ),
                      ),
                    ),
                    Flexible(
                      child: matches.isEmpty
                          ? sub('لا يوجد عامل مطابق')
                          : ListView.builder(
                              shrinkWrap: true,
                              itemCount: matches.length,
                              itemBuilder: (_, i) {
                                final w = matches[i],
                                    selected = w['id'] == chosen?['id'];
                                return ListTile(
                                  leading: ClipOval(child: workerAvatar(w, 44)),
                                  title: strong(w['name']),
                                  selected: selected,
                                  selectedTileColor: const Color(0xffe7f5f2),
                                  trailing: selected
                                      ? const Icon(
                                          Icons.check_circle,
                                          color: teal,
                                        )
                                      : null,
                                  enableFeedback: false,
                                  onTap: clicked(
                                    () => Navigator.pop(x, w['id']),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (id != null && f.c.mounted && id != chosen?['id']) {
      f.put('worker', id);
      f.put('link', null);
    }
  }

  return Material(
    color: const Color(0xffecf6f4),
    borderRadius: radius(19),
    child: ListTile(
      shape: RoundedRectangleBorder(borderRadius: radius(19)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      leading: chosen == null
          ? null
          : ClipOval(child: workerAvatar(chosen, 48)),
      title: sub('العامل', teal),
      subtitle: strong(chosen?['name'] ?? 'اختيار العامل'),
      trailing: fixed
          ? null
          : const Icon(Icons.expand_more_rounded, color: teal),
      enableFeedback: false,
      onTap: fixed ? null : clicked(choose),
    ),
  );
}

String currencyName(Session s) =>
    [
      'د.ع',
      'IQD',
      'د.ع.',
      'دينار',
      'دينار عراقي',
    ].contains(s.project['currency'])
    ? 'دينار عراقي'
    : s.project['currency'] ?? 'دينار عراقي';

Widget paymentAmount(
  Draft f, {
  bool fixed = false,
  String key = 'amount',
  String label = 'المبلغ',
  String? hint,
}) {
  final amount = f.n(key);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: font(15, FontWeight.w600)),
      small,
      TextField(
        key: ValueKey(key == 'amount' ? 'payment-amount' : 'money-$key'),
        controller: f.controllers.putIfAbsent(
          key,
          () => TextEditingController(text: amount > 0 ? format(amount) : ''),
        ),
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done,
        readOnly: fixed,
        inputFormatters: const [MoneyInput()],
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        onChanged: (text) => f.set(() {
          f.dirty = true;
          f.v[key] = number(text);
        }),
        style: font(29, FontWeight.w700, ocean),
        decoration: InputDecoration(
          hintText: hint ?? '0',
          hintStyle: font(28, FontWeight.w600, edge),
          suffixText: f.s.project['currency'],
          prefixIcon: const Icon(Icons.payments_outlined, color: teal),
          enabledBorder: OutlineInputBorder(
            borderSide: const BorderSide(color: Color(0xffbcd6d2)),
            borderRadius: radius(18),
          ),
        ),
      ),
      if (amount > 0) ...[
        small,
        Text(
          '${format(amount)} ${currencyName(f.s)}',
          textAlign: TextAlign.center,
          style: font(15, FontWeight.w600, teal),
        ),
      ],
    ],
  );
}

Widget paymentMethod(Draft f) => Row(
  children: [
    for (final choice in [
      ('كاش', Icons.payments_outlined),
      ('ماستر', Icons.credit_card_rounded),
    ]) ...[
      if (choice.$1 == 'ماستر') const SizedBox(width: 10),
      Expanded(
        child: Builder(
          builder: (_) {
            final picked = choice.$1 == f.v['method'];
            return Semantics(
              selected: picked,
              button: true,
              child: Material(
                color: picked ? const Color(0xffe6f5f1) : Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: radius(16),
                  side: BorderSide(
                    color: picked ? teal : line,
                    width: picked ? 1.6 : 1,
                  ),
                ),
                child: InkWell(
                  borderRadius: radius(16),
                  enableFeedback: false,
                  onTap: clicked(() => f.put('method', choice.$1)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 14,
                      horizontal: 8,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(choice.$2, size: 21, color: picked ? teal : muted),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            choice.$1,
                            style: font(
                              16,
                              FontWeight.w600,
                              picked ? teal : ink,
                            ),
                          ),
                        ),
                        if (picked) ...[
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.check_circle_rounded,
                            size: 16,
                            color: teal,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ],
  ],
);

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
  final loan = advance || request != null;
  edit(
    c,
    s,
    back
        ? 'استرجاع مبلغ'
        : loan
        ? 'تسجيل سلفة'
        : 'دفع للعامل',
    back ? 'recordWorkerReturn' : 'postWorkerPayment',
    (f) => [
      small,
      pickWorker(f, fixed: request != null),
      gap,
      paymentAmount(f, fixed: request != null),
      f.day('date', 'تاريخ الحركة'),
      if (!loan) ...[
        Text('النوع', style: font(15, FontWeight.w600)),
        choices(
          back ? ['رد سلفة', 'إرجاع زائد'] : ['أجر', 'تسديد رصيد سابق'],
          f.text('type') == (back ? 'رد سلفة' : 'أجر') ? 0 : 1,
          (i) => f.put(
            'type',
            (back ? ['رد سلفة', 'إرجاع زائد'] : ['أجر', 'تسديد رصيد سابق'])[i],
          ),
        ),
        small,
      ],
      Text('طريقة الدفع', style: font(15, FontWeight.w600)),
      small,
      paymentMethod(f),
      gap,
      if (back)
        f.select('link', 'ربط بسلفة سابقة • اختياري', {
          for (final e in rows(
            find(s.workers, f.v['worker'])?['history'],
          ).where((e) => e['type'] == 'سلفة' && e['kind'] == 'payment'))
            e['id']: "${e['date']} • ${s.cash(-e['amount'])}",
        }),
      if (back || loan) f.input('reference', 'المرجع • اختياري'),
      f.input('note', 'ملاحظة • اختيارية'),
    ],
    (f) {
      if (f.n('amount') <= 0 || f.n('amount') > 100000000000000)
        throw 'أدخل مبلغاً صحيحاً أكبر من صفر';
      if (find(s.workers, f.v['worker']) == null) throw 'اختر العامل';
      return {...f.v, 'confirm': true, 'request': request?['id']};
    },
    initial: {
      'worker': request?['worker'] ?? worker ?? s.workers.first['id'],
      'method': 'كاش',
      'type': back
          ? 'رد سلفة'
          : loan
          ? 'سلفة'
          : 'أجر',
      'amount': request?['amount'],
    },
    save: back || loan ? 'حفظ' : 'دفع',
    confirmTitle: back
        ? 'تأكيد الاسترجاع'
        : loan
        ? 'تأكيد السلفة'
        : 'تأكيد الدفع',
    review: (_) => '',
    reviewCard: (f) {
      final w = find(s.workers, f.v['worker'])!;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipOval(child: workerAvatar(w, 72)),
          small,
          strong(w['name']),
          gap,
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xffedf7f4),
              borderRadius: radius(19),
            ),
            child: Column(
              children: [
                sub(
                  back
                      ? 'ستستلم منه'
                      : loan
                      ? 'ستدفع له سلفة'
                      : 'ستدفع له',
                ),
                small,
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    s.cash(f.n('amount')),
                    style: font(27, FontWeight.w700, green),
                  ),
                ),
                small,
                sub(
                  "${f.text('method')}  •  ${isolate(dateDisplay(f.date))}",
                  teal,
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}
