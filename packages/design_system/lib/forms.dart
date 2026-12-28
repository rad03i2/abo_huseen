part of 'design_system.dart';

void message(BuildContext c, String text) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(
    SnackBar(
      content: Text(text),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: radius(16)),
    ),
  );

Future<bool> confirm(
  BuildContext c,
  String name,
  String body, {
  String ok = 'تأكيد',
}) => reviewDialog(
  c,
  name,
  Text(body, style: font(15, FontWeight.w500, muted).copyWith(height: 1.65)),
  ok: ok,
);

Future<bool> reviewDialog(
  BuildContext c,
  String title,
  Widget content, {
  String ok = 'تأكيد',
  bool local = false,
}) async {
  FocusManager.instance.primaryFocus?.unfocus();
  return await showDialog<bool>(
        context: c,
        builder: (x) => Dialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    style: font(20, FontWeight.w700),
                    textAlign: TextAlign.center,
                  ),
                  gap,
                  Flexible(child: SingleChildScrollView(child: content)),
                  if (local) ...[
                    small,
                    sub('سيُحفظ على الهاتف لحين المزامنة', amber),
                  ],
                  gap,
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: button(ok, () => Navigator.pop(x, true)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: button(
                          'إلغاء',
                          () => Navigator.pop(x, false),
                          outline: true,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ) ??
      false;
}

Widget field(
  String name,
  TextEditingController ctrl, {
  bool secret = false,
  bool ltr = false,
  bool phone = false,
  Widget? suffix,
  bool numeric = false,
  ValueChanged<String>? change,
  bool last = false,
  VoidCallback? submit,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(name, style: font()),
      small,
      TextField(
        key: ObjectKey(ctrl),
        controller: ctrl,
        textDirection: ltr || phone ? TextDirection.ltr : null,
        obscureText: secret,
        enableSuggestions: false,
        autocorrect: false,
        enableIMEPersonalizedLearning: false,
        autofillHints: null,
        keyboardType: phone
            ? TextInputType.phone
            : numeric
            ? TextInputType.number
            : TextInputType.text,
        textInputAction: last ? TextInputAction.done : TextInputAction.next,
        onSubmitted: (_) => submit?.call(),
        onChanged: change,
        decoration: InputDecoration(suffixIcon: suffix),
      ),
    ],
  ),
);

class Draft {
  Draft(this.c, this.s, this.v, this.set);
  final BuildContext c;
  final Session s;
  final RowData v;
  final StateSetter set;
  final controllers = <String, TextEditingController>{};
  bool dirty = false;
  void put(String key, dynamic value) => set(() {
    dirty = true;
    v[key] = value;
    if (controllers.containsKey(key) && controllers[key]!.text != '$value')
      controllers[key]!.text = '$value';
  });
  int n(String k) => number(v[k]) ?? 0;
  String get date => v['date'];
  String text(String k) => v[k]?.toString() ?? '';
  Widget input(
    String k,
    String label, {
    bool numeric = false,
    bool money = false,
    bool secret = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      field(
        label,
        controllers.putIfAbsent(k, () => TextEditingController(text: text(k))),
        phone: k == "phone",
        ltr: k == "username" || k == "password",
        secret: secret,
        numeric: numeric || money,
        change: (x) => set(() {
          dirty = true;
          v[k] = numeric || money ? number(x) : x;
        }),
      ),
      if (money && v[k] != null) sub(s.cash(n(k)), teal),
    ],
  );
  Widget select(
    String k,
    String name,
    Map<dynamic, String> values, {
    void Function(dynamic)? after,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(name, style: font()),
        small,
        DropdownButtonFormField<dynamic>(
          key: ValueKey('$k${v[k]}'),
          isExpanded: true,
          enableFeedback: false,
          onTap: playClick,
          initialValue: values.containsKey(v[k]) ? v[k] : null,
          items: values.entries
              .map((x) => DropdownMenuItem(value: x.key, child: Text(x.value)))
              .toList(),
          onChanged: (x) {
            playClick();
            put(k, x);
            after?.call(x);
          },
        ),
      ],
    ),
  );
  Widget options(String k, String name, List<String> values) =>
      select(k, name, {for (final x in values) x: x});
  Widget toggle(String k, String name) => SwitchListTile.adaptive(
    contentPadding: EdgeInsets.zero,
    title: Text(name),
    value: v[k] == true,
    enableFeedback: false,
    onChanged: (x) {
      playClick();
      put(k, x);
    },
  );
  Widget day([
    String k = 'date',
    String name = 'التاريخ الفعلي',
    VoidCallback? after,
  ]) => tile(
    name,
    () async {
      final d = await showDatePicker(
        context: c,
        initialDate: dt(v[k] ?? date),
        firstDate: DateTime(1900),
        lastDate: DateTime(2199),
      );
      if (d != null && c.mounted) {
        playClick();
        put(k, iso(d));
        after?.call();
      }
    },
    image: 'spiral_calendar',
    end: Text(isolate(dateDisplay(v[k] ?? date))),
  );
  Widget location([String k = 'location']) => const SizedBox.shrink();
  /* Legacy locations are retained in historical records.
  Widget oldLocation([String k = 'location']) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      input(k, 'موقع العمل • اختياري'),
      Wrap(
        children: [
          for (final x in {
            'الورشة',
            'العمارة',
            'البيت',
            'المجمّع',
            ...?s.project['locations']?.toString().split('،'),
          })
            if (x.trim().isNotEmpty) link(x, () => put(k, x)),
        ],
      ),
    ],
  );
  */
  Widget counter(String k, String name, String unit, {String? image}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (image == null) strong(name) else section(name, image: image),
      sub(unit),
      Row(
        children: [
          iconButton(
            'زيادة $name',
            FluentIcons.add_24_regular,
            () => put(k, n(k) + 1),
          ),
          Expanded(
            child: TextField(
              key: ObjectKey(
                controllers.putIfAbsent(
                  k,
                  () => TextEditingController(text: '${n(k)}'),
                ),
              ),
              controller: controllers[k],
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              onChanged: (x) => set(() {
                dirty = true;
                v[k] = number(x);
              }),
              decoration: InputDecoration(
                hintText: '0',
                errorText: n(k) < 0 ? 'كمية سالبة' : null,
              ),
            ),
          ),
          iconButton('إنقاص $name', FluentIcons.subtract_24_regular, () {
            if (n(k) > 0) put(k, n(k) - 1);
          }),
        ],
      ),
    ],
  );
}

Future<RowData?> edit(
  BuildContext c,
  Session s,
  String name,
  String op,
  List<Widget> Function(Draft) fields,
  RowData Function(Draft) args, {
  RowData? initial,
  String? save,
  String? confirmTitle,
  String Function(Draft)? review,
  void Function(RowData)? done,
  String Function(Draft)? action,
  Widget Function(Draft)? reviewCard,
}) async {
  final values = {'date': s.today, ...?initial};
  Draft? draft;
  ModalRoute<dynamic>? sheetRoute;
  bool busy = false;
  String error = '';
  RowData? pending;
  var version = s.data['version'];
  final project = s.project['id'];
  final result = await showModalBottomSheet<RowData>(
    context: c,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: false,
    enableDrag: false,
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(c)
        ? AnimationStyle.noAnimation
        : const AnimationStyle(duration: Duration(milliseconds: 240)),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        sheetRoute ??= ModalRoute.of(ctx);
        final f = draft ??= Draft(ctx, s, values, set);
        Future<void> close() async {
          if (busy) return;
          if (!f.dirty ||
              await confirm(
                ctx,
                'ترك المسودة؟',
                'ستفقد التغييرات غير المحفوظة',
              )) {
            if (ctx.mounted) Navigator.pop(ctx);
          }
        }

        Future<void> submit() async {
          if (busy) return;
          FocusManager.instance.primaryFocus?.unfocus();
          FocusScope.of(ctx).unfocus();
          unawaited(
            SystemChannels.textInput.invokeMethod<void>('TextInput.hide'),
          );
          set(() {
            busy = true;
            error = '';
          });
          try {
            if (s.offline && !s.canQueue(action?.call(f) ?? op))
              throw 'هذا الإجراء يحتاج إلى اتصال بالإنترنت';
            if (pending == null) {
              final payload = args(f);
              if (version != s.data['version']) {
                version = s.data['version'];
                throw 'تغيّرت البيانات. راجع الأرقام قبل الاعتماد مجدداً';
              }
              if (review != null) {
                var text = review(f);
                const serverReview = {
                  'saveAttendanceBatch',
                  'receiveContractorPayment',
                  'allocateExistingReceipt',
                  'refundContractorPayment',
                  'reviewRequest',
                  'opening',
                  'expandOpening',
                  'adjust',
                  'reverseEntry',
                  'priceAttendance',
                  'correctWork',
                };
                if (s.manager && serverReview.contains(op) && !s.offline) {
                  try {
                    final preview = await s.call({
                      ...s.command(
                        'preview',
                        payload,
                        f.date,
                        version: version,
                        projectId: project,
                      ),
                      'command': op,
                    });
                    if (!ctx.mounted) return;
                    final entries = rows(preview['days']);
                    text = [
                      text,
                      if (preview['after'] != null)
                        'الرصيد عند نهاية ${f.date} • ${s.cash(preview['after'])}',
                      if (preview['available'] != null)
                        'المتاح من السند • ${s.cash(preview['available'])}',
                      for (final row in rows(preview['released']))
                        'إعادة فتح • ${cats[row['cat']]} • ${s.cash(row['value'])}',
                      for (final row in entries)
                        "${row['name']} • ${row['date']} • ${row['state']} • ${row['minutes']} د + ${row['overtime']} د • ${row['pending'] ? 'غير مسعر' : s.cash(row['amount'])}",
                    ].join('\n');
                  } catch (e) {
                    if (e != disconnected || !s.canQueue(op)) rethrow;
                  }
                }
                final local = s.offline || s.pendingWork.isNotEmpty;
                if (!ctx.mounted) return;
                final approved = await reviewDialog(
                  ctx,
                  confirmTitle ?? 'تأكيد الحفظ',
                  reviewCard?.call(f) ??
                      Text(text, style: font(15).copyWith(height: 1.65)),
                  local: local,
                );
                if (approved != true || !ctx.mounted) return;
              }
              pending = s.command(
                action?.call(f) ?? op,
                payload,
                f.date,
                version: version,
                projectId: project,
              );
            }
            final r = await s.write(pending!);
            s.effect(
              op == 'createWorker' ? 'subscriber_added' : 'payment_success',
            );
            if (ctx.mounted) Navigator.pop(ctx, r);
          } catch (e) {
            s.effect('payment_failed');
            if (e != disconnected) {
              pending = null;
              if (!s.offline) await s.retry();
            }
            error = e is String
                ? e
                : 'تعذّر إكمال العملية. تحقق من البيانات وأعد المحاولة';
          } finally {
            if (ctx.mounted) set(() => busy = false);
          }
        }

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (popped, _) {
            if (!popped) close();
          },
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xffccdbda),
                          borderRadius: radius(4),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(name, style: font(20, FontWeight.w700)),
                        ),
                        iconButton(
                          'إغلاق',
                          FluentIcons.dismiss_24_regular,
                          close,
                        ),
                      ],
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        child: ExcludeFocus(
                          excluding: busy || pending != null,
                          child: AbsorbPointer(
                            absorbing: busy || pending != null,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (s.project.isNotEmpty &&
                                    op != 'createProject' &&
                                    op != 'postWorkerPayment' &&
                                    op != 'recordWorkerReturn')
                                  sub(s.project['name']),
                                ...fields(f),
                                gap,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (error.isNotEmpty) sub(error, red),
                    small,
                    button(
                      busy
                          ? 'جارٍ الحفظ…'
                          : pending != null
                          ? 'تحقق وأعد المحاولة'
                          : save ?? 'حفظ',
                      busy ? null : submit,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
  // A modal's pop future completes before its closing animation. Dispose
  // editing controllers only after the route has left the overlay.
  final closed = draft;
  if (closed != null) {
    unawaited(
      (sheetRoute?.completed ?? Future<dynamic>.value()).then<void>((_) {
        for (final controller in closed.controllers.values) {
          controller.dispose();
        }
        closed.controllers.clear();
      }),
    );
  }
  if (result != null && result['queued'] != true && c.mounted)
    done?.call(result);
  return result;
}
