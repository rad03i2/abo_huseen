part of 'design_system.dart';

Future<T?> _local<T>(String user, String method, [String? pin]) =>
    runtime.invokeMethod<T>('localLock', {
      'user': user,
      'method': method,
      if (pin != null) 'pin': pin,
    });

const _lockTimes = {
  0: 'فوراً',
  30: '30 ثانية',
  60: 'دقيقة واحدة',
  120: 'دقيقتان',
  300: '5 دقائق',
};

// Count sleep as well as active CPU time. Changing the clock backwards
// cannot extend access. A cold start never enters this path.
@visibleForTesting
bool shouldRelock(int seconds, Duration wall, Duration running) {
  final limit = Duration(seconds: seconds);
  return wall.isNegative || wall >= limit || running >= limit;
}

class _Gate extends StatefulWidget {
  final GlobalKey<NavigatorState> navigation;
  const _Gate({
    super.key,
    required this.navigation,
    required this.s,
    required this.child,
  });
  final Session s;
  final Widget child;
  @override
  State<_Gate> createState() => _GateState();
}

class _GateState extends State<_Gate> with WidgetsBindingObserver {
  Session get s => widget.s;
  int delaySeconds = 30;
  DateTime? away;
  final elapsed = Stopwatch();
  void setEnabled(bool value) => setState(() {
    enabled = value;
    if (!value) delaySeconds = 30;
  });
  String get user => s.auth['username'] ?? '';
  bool enabled = false,
      checking = true,
      blocked = true,
      busy = false,
      forgot = false,
      reset = false;
  String error = '', digits = '';
  int epoch = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(read());
  }

  @override
  void dispose() {
    epoch++;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> read() async {
    final run = ++epoch;
    if (!Platform.isAndroid || demo || user.isEmpty) {
      checking = blocked = false;
      return;
    }
    try {
      final on = await _local<bool>(user, 'status');
      final delay = on == true ? await _local<int>(user, 'delay') : null;
      if (!mounted || epoch != run) return;
      setState(() {
        checking = false;
        enabled = blocked = on != false;
        delaySeconds = delay ?? 30;
      });
      if (enabled) await biometric();
    } catch (_) {
      if (mounted && epoch == run)
        setState(() {
          checking = false;
          enabled = blocked = true;
          error = 'تعذّر قراءة القفل';
        });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && enabled && away == null) {
      epoch++;
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        away = DateTime.now();
        elapsed
          ..reset()
          ..start();
        busy = forgot = reset = false;
        error = digits = '';
      });
    }
    if (state == AppLifecycleState.resumed) {
      final start = away;
      if (start != null) {
        elapsed.stop();
        setState(() {
          if (enabled &&
              shouldRelock(
                delaySeconds,
                DateTime.now().difference(start),
                elapsed.elapsed,
              )) {
            blocked = true;
          }
          away = null;
        });
      }
      needAnswer = true;
      if (blocked && enabled) {
        unawaited(biometric());
      } else {
        checkAnswer();
      }
    }
  }

  bool checkingAnswer = false;
  bool needAnswer = true;
  void checkAnswer() {
    if (!needAnswer ||
        away != null ||
        checkingAnswer ||
        checking ||
        blocked ||
        !s.active ||
        s.restoring ||
        s.locked ||
        s.data.isEmpty)
      return;
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed)
      return;
    checkingAnswer = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (!mounted || blocked || s.locked || !s.active) return;
        final nav = widget.navigation.currentState;
        if (nav == null) return;
        needAnswer = false;
        final answer = await runtime.invokeMapMethod<String, dynamic>(
          'takeAnswer',
          user,
        );
        if (answer == null) {
          await openRoomNotice(nav);
          return;
        }
        if (!mounted || blocked || !nav.mounted || s.locked || !s.active)
          return;
        await nav.push(
          MaterialPageRoute(
            builder: (_) => _VoiceRoom(
              s,
              answer['project'],
              answer['staff'],
              meeting: answer['meeting'],
              direct: (answer['direct'] ?? '') == '' ? null : answer['direct'],
              incoming: true,
            ),
          ),
        );
      } catch (_) {
      } finally {
        checkingAnswer = false;
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  Future<void> openRoomNotice(NavigatorState nav) async {
    final generation = s.generation;
    bool safe() =>
        mounted &&
        nav.mounted &&
        !blocked &&
        !s.locked &&
        s.active &&
        generation == s.generation &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (!safe()) return;
    final route = await runtime.invokeMapMethod<String, dynamic>(
      'takeChat',
      user,
    );
    if (!safe() || route == null) return;
    final project = route['project'] as String;
    final staff = route['staff'] == true;
    final direct = route['direct'] as String? ?? '';
    try {
      final access = await s.call({
        'project': project,
        'action': staff ? 'staffComm' : 'comm',
        'args': {'summary': true, 'splitInbox': true},
      });
      if (!safe() || access['project'] != project || access['username'] != user)
        return;
      if (s.project['id'] != project) {
        if (!await confirm(
              nav.overlay!.context,
              'تبديل المشروع؟',
              'تحتاج هذه الرسالة إلى تبديل المشروع. سيبقى مشروعك الحالي محفوظاً.',
              ok: 'تبديل',
            ) ||
            !safe())
          return;
        await s.refresh(projectId: project, useCache: false);
      }
      if (!safe() || s.project['id'] != project) return;
      unawaited(
        nav.push<void>(
          MaterialPageRoute(
            builder: (_) => direct.isNotEmpty
                ? _PrivateChat(s, project, direct)
                : _Communication(s, true, project, staff, notice: route['seq']),
          ),
        ),
      );
    } catch (_) {
      if (safe())
        message(nav.overlay!.context, 'تعذّر التحقق من صلاحية فتح المجموعة');
    }
  }

  void unlock() {
    epoch++;
    setState(() {
      blocked = busy = forgot = reset = false;
      error = digits = '';
    });
    unawaited(runtime.invokeMethod<void>('cancelAuth').catchError((_) {}));
  }

  Future<void> biometric() async {
    final run = epoch;
    try {
      final ok = await runtime.invokeMethod<bool>('authenticate');
      if (mounted && run == epoch && ok == true && blocked) unlock();
    } catch (_) {}
  }

  Future<RowData> recovery(String action, [String? pin]) async {
    final d = await _local<String>(user, 'device');
    return s.call({
      'project': s.project['id'],
      'action': action,
      'args': {'device': d, if (pin != null) 'pin': pin},
    });
  }

  Future<void> request() async {
    final run = epoch;
    setState(() => busy = true);
    try {
      await recovery('pinRequest');
      if (mounted && epoch == run)
        setState(() {
          reset = true;
          forgot = false;
          digits = '';
          error = 'اطلب الرمز المؤقت من المدير';
        });
    } catch (_) {
      if (mounted && epoch == run)
        setState(() => error = 'تعذّر الطلب، تحقق من الاتصال والمشروع');
    } finally {
      if (mounted && epoch == run) setState(() => busy = false);
    }
  }

  Future<void> enter(String digit) async {
    if (busy || digits.length >= 4) return;
    setState(() {
      digits += digit;
      error = '';
    });
    if (digits.length < 4) return;
    final run = epoch;
    setState(() => busy = true);
    try {
      if (reset) {
        final value = digits;
        final r = await recovery('pinVerify', value);
        if (!mounted || epoch != run) return;
        if (r['ok'] != true) throw 'الرمز غير صالح أو انتهت مدته';
        await _local<bool>(user, 'set', value);
      } else if (await _local<bool>(user, 'check', digits) != true) {
        throw 'رمز غير صحيح أو محاولات كثيرة. انتظر ثم أعد المحاولة';
      }
      if (mounted && epoch == run) unlock();
    } catch (e) {
      if (mounted && epoch == run)
        setState(() {
          digits = '';
          error = e is String ? e : 'تعذّر التحقق';
        });
    } finally {
      if (mounted && epoch == run) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    if (!Platform.isAndroid || demo || user.isEmpty) return widget.child;
    checkAnswer();
    final allowReset = !s.manager || s.data['supervisor'] == true;
    return Stack(
      children: [
        ExcludeFocus(
          excluding: blocked || away != null,
          child: Offstage(
            offstage: blocked || away != null,
            child: widget.child,
          ),
        ),
        if (away != null)
          const Positioned.fill(child: ColoredBox(color: bg))
        else if (blocked)
          Positioned.fill(
            child: Material(
              color: bg,
              child: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 330),
                      child: checking
                          ? const Center(child: CircularProgressIndicator())
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const CircleAvatar(
                                  radius: 36,
                                  backgroundColor: Color(0xffd9f1ed),
                                  child: Icon(
                                    Icons.lock_rounded,
                                    color: teal,
                                    size: 32,
                                  ),
                                ),
                                gap,
                                Text(
                                  forgot
                                      ? 'استعادة الدخول'
                                      : reset
                                      ? 'رمز المدير المؤقت'
                                      : 'أدخل رمز القفل',
                                  style: font(21, FontWeight.w700),
                                ),
                                gap,
                                if (forgot) ...[
                                  sub(
                                    'سيصل طلبك إلى المدير الأساسي. بعد أن يعطيك الرمز أدخله على هذا الجهاز خلال 15 دقيقة.',
                                  ),
                                  gap,
                                  button(
                                    'إرسال طلب إلى المدير',
                                    busy ? null : request,
                                  ),
                                  link(
                                    'لديّ رمز من المدير',
                                    () => setState(() {
                                      forgot = false;
                                      reset = true;
                                    }),
                                  ),
                                ] else ...[
                                  Directionality(
                                    textDirection: TextDirection.ltr,
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        for (var i = 0; i < 4; i++)
                                          Padding(
                                            padding: const EdgeInsets.all(8),
                                            child: CircleAvatar(
                                              radius: 7,
                                              backgroundColor: i < digits.length
                                                  ? teal
                                                  : const Color(0xffcedcdb),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  gap,
                                  Directionality(
                                    textDirection: TextDirection.ltr,
                                    child: Wrap(
                                      alignment: WrapAlignment.center,
                                      children: [
                                        for (final n in [
                                          '1',
                                          '2',
                                          '3',
                                          '4',
                                          '5',
                                          '6',
                                          '7',
                                          '8',
                                          '9',
                                          'bio',
                                          '0',
                                          'delete',
                                        ])
                                          FractionallySizedBox(
                                            widthFactor: .32,
                                            child: SizedBox(
                                              height: 66,
                                              child: TextButton(
                                                onPressed: busy
                                                    ? null
                                                    : () => n == 'bio'
                                                          ? biometric()
                                                          : n == 'delete'
                                                          ? setState(() {
                                                              if (digits
                                                                  .isNotEmpty)
                                                                digits = digits
                                                                    .substring(
                                                                      0,
                                                                      digits.length -
                                                                          1,
                                                                    );
                                                            })
                                                          : enter(n),
                                                child: n == 'bio'
                                                    ? const Icon(
                                                        Icons
                                                            .fingerprint_rounded,
                                                        size: 32,
                                                      )
                                                    : n == 'delete'
                                                    ? const Icon(
                                                        Icons
                                                            .backspace_outlined,
                                                      )
                                                    : Text(
                                                        n,
                                                        style: font(
                                                          26,
                                                          FontWeight.w600,
                                                        ),
                                                      ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (!reset && allowReset)
                                    link(
                                      'نسيت رمز PIN',
                                      () => setState(() {
                                        forgot = true;
                                        digits = error = '';
                                      }),
                                    ),
                                ],
                                if (forgot || reset)
                                  link(
                                    'العودة لرمز التطبيق',
                                    () => setState(() {
                                      reset = forgot = false;
                                      digits = error = '';
                                    }),
                                  ),
                                if (error.isNotEmpty) sub(error, red),
                                if (busy) const CircularProgressIndicator(),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

Future<String?> _pinForm(
  BuildContext context,
  String title, {
  bool repeat = true,
}) async {
  final pin = TextEditingController(), confirmPin = TextEditingController();
  String error = '';
  final result = await showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        Widget box(TextEditingController ctrl, String name) => TextField(
          controller: ctrl,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          enableIMEPersonalizedLearning: false,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          textDirection: TextDirection.ltr,
          maxLength: 4,
          textAlign: TextAlign.center,
          decoration: InputDecoration(labelText: name, counterText: ''),
        );
        return AlertDialog(
          title: strong(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                box(pin, 'أربعة أرقام'),
                if (repeat) ...[gap, box(confirmPin, 'تأكيد الرمز')],
                if (error.isNotEmpty) sub(error, red),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                if (pin.text.length != 4 ||
                    repeat && pin.text != confirmPin.text) {
                  set(() => error = 'أدخل أربعة أرقام متطابقة');
                  return;
                }
                Navigator.pop(c, pin.text);
              },
              child: const Text('تأكيد'),
            ),
          ],
        );
      },
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) {
    pin.dispose();
    confirmPin.dispose();
  });
  return result;
}

Widget lockTile(BuildContext c, Session s) {
  final gate = c.findAncestorStateOfType<_GateState>();
  Future<void> settings() async {
    if (gate == null) return;
    final user = gate.user;
    try {
      final current = gate.enabled;
      if (current) {
        final old = await _pinForm(c, 'تأكيد رمزك الحالي', repeat: false);
        if (old == null || !c.mounted || user != gate.user) return;
        if (await _local<bool>(user, 'check', old) != true)
          throw 'تحقق من الرمز أو انتظر قليلًا';
        if (!c.mounted) return;
        final change = await showDialog<String>(
          context: c,
          builder: (x) => SimpleDialog(
            title: strong('قفل التطبيق'),
            children: [
              SimpleDialogOption(
                onPressed: () => Navigator.pop(x, 'delay'),
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.timer_outlined, color: teal),
                  title: strong('مهلة القفل'),
                  subtitle: sub(_lockTimes[gate.delaySeconds]!),
                ),
              ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(x, 'pin'),
                child: strong('تغيير الرمز'),
              ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(x, 'off'),
                child: sub('إيقاف القفل', red),
              ),
            ],
          ),
        );
        if (change == null || !c.mounted || user != gate.user) return;
        if (change == 'delay') {
          final chosen = await showDialog<int>(
            context: c,
            builder: (x) => SimpleDialog(
              title: strong('القفل بعد مغادرة التطبيق'),
              children: [
                for (final option in _lockTimes.entries)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(x, option.key),
                    child: Row(
                      children: [
                        Expanded(child: Text(option.value)),
                        if (option.key == gate.delaySeconds)
                          const Icon(Icons.check_circle, color: teal),
                      ],
                    ),
                  ),
              ],
            ),
          );
          if (chosen == null ||
              !c.mounted ||
              !gate.mounted ||
              gate.user != user)
            return;
          if (await runtime.invokeMethod<bool>('localLock', {
                'method': 'setDelay',
                'user': user,
                'seconds': chosen,
                'pin': old,
              }) !=
              true)
            throw 'تعذّر حفظ المهلة';
          if (gate.mounted) gate.delaySeconds = chosen;
          if (c.mounted) message(c, 'تم حفظ مهلة القفل');
          return;
        }
        if (change == 'off') {
          if (await _local<bool>(user, 'disable', old) != true)
            throw 'تعذّر إيقاف القفل';
          if (gate.mounted) gate.setEnabled(false);
          if (c.mounted) message(c, 'توقف القفل');
          return;
        }
      }
      final next = await _pinForm(c, 'اختر رمز قفل التطبيق');
      if (next == null || !c.mounted || user != gate.user) return;
      await _local<bool>(user, 'set', next);
      if (gate.mounted) gate.setEnabled(true);
      if (c.mounted) message(c, 'تم حفظ الرمز. ستظهر البصمة تلقائيًا إن توفرت');
    } catch (e) {
      if (c.mounted) message(c, e is String ? e : 'تعذّر تغيير إعدادات القفل');
    }
  }

  return panel([
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const CircleAvatar(
        backgroundColor: Color(0xffdcf2ed),
        child: Icon(Icons.fingerprint_rounded, color: teal),
      ),
      title: strong('قفل التطبيق'),
      subtitle: sub('رمز من 4 أرقام وبصمة الجهاز'),
      trailing: const Icon(Icons.chevron_left_rounded),
      onTap: settings,
    ),
    if (s.manager && s.data['supervisor'] != true)
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.lock_reset_rounded, color: teal),
        title: strong('طلبات استعادة القفل'),
        onTap: () => pinRequests(c, s),
      ),
  ]);
}

Future<void> pinRequests(BuildContext c, Session s) async {
  final project = s.project['id'];
  try {
    final data = await s.call({
      'action': 'pinList',
      'project': project,
      'args': {},
    });
    if (!c.mounted || project != s.project['id']) return;
    final requests = rows(data['requests']);
    final r = await showModalBottomSheet<RowData>(
      context: c,
      showDragHandle: true,
      builder: (x) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Center(child: strong('استعادة قفل التطبيق')),
            gap,
            if (requests.isEmpty) Center(child: sub('لا توجد طلبات معلّقة')),
            gap,
            for (final item in requests)
              ListTile(
                title: strong('${item["name"]} ${item["code"] ?? ""}'),
                subtitle: sub(stamp(item['created'])),
                trailing: const Text('تعيين رمز'),
                onTap: () => Navigator.pop(x, item),
              ),
          ],
        ),
      ),
    );
    if (!c.mounted || r == null) return;
    final pin = await _pinForm(c, 'رمز مؤقت • ${r["name"]}');
    if (pin == null || !c.mounted || project != s.project['id']) return;
    await s.call({
      'project': project,
      'action': 'pinSet',
      'args': {'id': r['id'], 'pin': pin},
    });
    if (c.mounted)
      message(c, 'سلّم الرمز لصاحب الطلب مباشرةً. صالح لمدة 15 دقيقة');
  } catch (e) {
    if (c.mounted) message(c, e is String ? e : 'تعذّر جلب الطلبات');
  }
}
