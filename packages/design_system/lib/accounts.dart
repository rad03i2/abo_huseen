part of 'design_system.dart';

Widget profilePhoto(String source, double size) {
  Widget fallback() => Icon(Icons.account_circle, size: size, color: teal);
  try {
    return ClipOval(
      child: Image.memory(
        base64Decode(source),
        width: size,
        height: size,
        cacheWidth: 160,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback(),
      ),
    );
  } on FormatException {
    return fallback();
  }
}

Widget photoControl(BuildContext c, Session s) => Center(
  child: TextButton.icon(
    onPressed: clicked(() async {
      final generation = s.generation;
      try {
        final source = await showModalBottomSheet<String>(
          context: c,
          showDragHandle: true,
          useSafeArea: true,
          builder: (x) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  strong('تغيير الصورة الشخصية'),
                  gap,
                  for (final choice in [
                    ('camera', Icons.photo_camera_outlined, 'التقاط صورة'),
                    (
                      'gallery',
                      Icons.photo_library_outlined,
                      'اختيار من الاستوديو',
                    ),
                  ])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: const Color(0xffe6f4f2),
                        child: Icon(choice.$2, color: teal),
                      ),
                      title: strong(choice.$3),
                      onTap: clicked(() => Navigator.pop(x, choice.$1)),
                      enableFeedback: false,
                    ),
                ],
              ),
            ),
          ),
        );
        if (source == null || !c.mounted || s.generation != generation) return;
        final image = await runtime.invokeMethod<String>('pickPhoto', source);
        if (image == null ||
            !c.mounted ||
            !s.active ||
            generation != s.generation)
          return;
        if (!await reviewDialog(
          c,
          'تغيير الصورة',
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              profilePhoto(image, 96),
              gap,
              sub('ستظهر صورتك لأعضاء فريقك في سِجلّ.'),
            ],
          ),
          ok: 'حفظ الصورة',
        ))
          return;
        if (generation != s.generation) return;
        await s.write(s.command('portrait', {'photo': image}, s.today));
        s.effect('payment_success');
      } catch (e) {
        if (c.mounted)
          message(c, e is String ? e : 'تعذّر حفظ الصورة، اختر صورة أخرى');
      }
    }),
    icon: const Icon(Icons.add_a_photo_outlined),
    label: const Text('تغيير الصورة الشخصية'),
  ),
);

Widget phoneControl(Draft f) => TextButton.icon(
  onPressed: clicked(() async {
    try {
      final phone = await runtime.invokeMethod<String>('pickPhone');
      if (phone != null && f.c.mounted) f.put('phone', phone);
    } catch (_) {
      if (f.c.mounted)
        message(f.c, 'تعذّر فتح جهات الاتصال. يمكنك كتابة الرقم يدوياً.');
    }
  }),
  icon: const Icon(Icons.contacts_outlined),
  label: const Text('جلب من جهة الاتصال'),
);

String whatsappNumber(String? phone) {
  var s = (phone ?? '').trim();
  const digits = '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹';
  s = s
      .replaceAllMapped(
        RegExp('[٠-٩۰-۹]'),
        (m) => '${digits.indexOf(m[0]!) % 10}',
      )
      .replaceAll(RegExp(r'[\s()\-\u200e\u200f]'), '');
  if (s.startsWith('00'))
    s = s.substring(2);
  else if (s.startsWith('+'))
    s = s.substring(1);
  else if (RegExp(r'^07\d{9}$').hasMatch(s))
    s = '964${s.substring(1)}';
  else if (RegExp(r'^7\d{9}$').hasMatch(s))
    s = '964$s';
  if (s.startsWith('9640')) s = '964${s.substring(4)}';
  if (s.startsWith('964') && !RegExp(r'^9647\d{9}$').hasMatch(s)) return '';
  return RegExp(r'^[1-9]\d{7,14}$').hasMatch(s) ? s : '';
}

void supervisorList(BuildContext c, Session s) {
  page(c, 'المشرفون', (x, _) {
    final users = rows(s.data['supervisors']);
    final projects = rows(s.data['projects']);
    return [
      button(
        'إضافة مشرف',
        () => edit(
          x,
          s,
          'إضافة مشرف',
          'newSupervisor',
          (f) => [
            f.input('display', 'اسم المشرف'),
            f.input('username', 'اسم المستخدم بالإنجليزية'),
            f.input(
              'password',
              'كلمة المرور • 10 أحرف على الأقل',
              secret: true,
            ),
            f.input('phone', 'رقم الهاتف'),
            phoneControl(f),
            section('مواقع العمل المتاحة', image: 'building_construction'),
            for (final p in projects) f.toggle(p['id'], p['name']),
            sub('يستخدم تطبيق المدير دون صلاحية إدارة حسابات الفريق.'),
          ],
          (f) => {
            for (final k in ['username', 'password', 'phone', 'display'])
              k: f.text(k),
            'sites': [
              for (final p in projects)
                if (f.v[p['id']] == true) p['id'],
            ],
          },
          initial: {s.project['id']: true},
          review: (f) => 'تأكيد إضافة ${f.text("display")} كمشرف؟',
          save: 'حفظ المشرف',
        ),
      ),
      if (users.isEmpty) empty('لم تضف مشرفين بعد'),
      for (final u in users) ...[
        gap,
        panel([
          Row(
            children: [
              if ((u['photo'] ?? '').isNotEmpty)
                profilePhoto(u['photo'], 52)
              else
                art('role_manager', 52),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [strong(u['name']), sub(isolate(u['username']))],
                ),
              ),
              badge(u['disabled'] == true ? 'موقوف' : 'نشط'),
            ],
          ),
          small,
          sub(
            projects
                .where((p) => u['sites'].contains(p['id']))
                .map((p) => p['name'])
                .join(' • '),
          ),
          gap,
          ...accessControls(x, s, u, worker: false),
        ]),
      ],
    ];
  }, session: s);
}

List<Widget> accessControls(
  BuildContext c,
  Session s,
  RowData u, {
  required bool worker,
}) {
  final exists = u['username'] != null,
      disabled = worker ? u['access'] == 'موقوف' : u['disabled'] == true;
  final target = <String, dynamic>{
    if (worker) 'worker': u['id'] else 'username': u['username'],
  };
  Future<void> change(
    String op,
    String label,
    String detail, {
    bool openQr = false,
  }) async {
    final epoch = s.generation, project = s.project['id'];
    if (!await confirm(c, label, detail, ok: 'تأكيد')) return;
    if (!c.mounted || epoch != s.generation || project != s.project['id'])
      return;
    try {
      await s.write(
        s.command(op, {
          ...target,
          if (op == 'setAccess') 'enabled': disabled,
        }, s.today),
      );
      if (openQr &&
          c.mounted &&
          epoch == s.generation &&
          project == s.project['id']) {
        final updated = s.workers.where((w) => w['id'] == u['id']).firstOrNull;
        if (updated?['shareable'] == true) {
          await showDialog<void>(
            context: c,
            builder: (_) => _WorkerQr(s, updated!),
          );
          return;
        }
      }
      s.effect('payment_success');
    } catch (e) {
      if (c.mounted) message(c, e is String ? e : disconnected);
    }
  }

  return [
    if (!disabled && u['shareable'] == true)
      button(
        'مشاركة معلومات الدخول',
        () => showDialog<void>(
          context: c,
          barrierDismissible: false,
          builder: (_) => _ShareAccess(s, u, target, worker),
        ),
      ),
    if (worker && !disabled && u['shareable'] == true)
      const SizedBox(height: 14),
    if (worker && !disabled && u['shareable'] == true)
      OutlinedButton.icon(
        icon: const Icon(Icons.qr_code_rounded),
        label: const Text('عرض باركود الدخول'),
        onPressed: clicked(
          () => showDialog<void>(context: c, builder: (_) => _WorkerQr(s, u)),
        ),
      ),
    if (worker && !disabled && u['shareable'] != true)
      OutlinedButton.icon(
        icon: const Icon(Icons.qr_code_rounded),
        label: const Text('تجهيز الباركود والمشاركة'),
        onPressed: clicked(
          () => change(
            'issueWorker',
            'تجهيز دخول ${u["name"]}',
            exists
                ? 'لتفعيل المشاركة سنستبدل كلمة المرور الحالية ونخرج العامل من أجهزته. شاركه البيانات الجديدة بعد التأكيد.'
                : 'سننشئ بيانات دخول لهذا العامل ونعرض باركوداً لمرة واحدة.',
            openQr: true,
          ),
        ),
      ),
    if (worker && !disabled)
      link(
        exists ? 'إنشاء كلمة مرور جديدة' : 'إنشاء بيانات الدخول',
        () => change(
          'issueWorker',
          'دخول ${u["name"]}',
          exists
              ? 'سيخرج العامل من أجهزته ولن تعمل كلمته القديمة.'
              : 'سيُنشأ اسم وكلمة مرور قابلان للمشاركة.',
        ),
      ),
    if (exists)
      link(
        disabled ? 'تنشيط الحساب' : 'تعطيل الحساب',
        () => change(
          'setAccess',
          disabled ? 'تنشيط الحساب' : 'تعطيل الحساب',
          disabled
              ? 'السماح لـ ${u["name"]} بالدخول مجدداً؟'
              : 'سيتوقف الدخول ويخرج ${u["name"]} عند الاتصال بالخادم.',
        ),
      ),
  ];
}

class _ShareAccess extends StatefulWidget {
  const _ShareAccess(this.s, this.user, this.target, this.worker);
  final Session s;
  final RowData user, target;
  final bool worker;
  @override
  State<_ShareAccess> createState() => _ShareAccessState();
}

class _ShareAccessState extends State<_ShareAccess> {
  bool busy = false;
  String label = '', error = '';
  double? progress;
  String get phone => whatsappNumber(widget.user['phone']);
  Future<void> send(bool attach) async {
    if (busy) return;
    final s = widget.s, epoch = s.generation, project = s.project['id'];
    final pkg = widget.worker ? 'iq.sijil.worker' : 'iq.sijil.manager';
    final role = widget.worker ? 'العامل' : 'المدير';
    setState(() {
      busy = true;
      error = '';
      progress = null;
      label = attach ? 'التحقق من أحدث إصدار…' : 'تجهيز بيانات الدخول…';
    });
    try {
      if (attach) {
        final release = await findUpdate(!widget.worker, current: 1);
        if (release == null) throw const FormatException();
        if (!mounted) return;
        _events.setMethodCallHandler((call) async {
          if (call.method == 'shareProgress' && mounted) {
            final a = call.arguments;
            setState(() {
              progress = (a['done'] as num) / (a['total'] as num);
              label = a['phase'] == 'verify'
                  ? 'التحقق من التوقيع…'
                  : 'تنزيل التطبيق • ${(progress! * 100).floor()}٪';
            });
          }
        });
        setState(() => label = 'تجهيز نسخة ${release.version}');
        await runtime.invokeMethod('prepareShare', {
          ...release.install,
          'pkg': pkg,
        });
      }
      if (!mounted || epoch != s.generation || project != s.project['id'])
        return;
      final data = await s.call({
        'action': widget.worker ? 'workerInvite' : 'shareLogin',
        'project': project,
        'args': {...widget.target, if (widget.worker) 'qr': false},
      });
      if (!mounted || epoch != s.generation || project != s.project['id'])
        return;
      if (whatsappNumber(data['phone']) != phone ||
          data['username'] != widget.user['username'])
        throw 'تغيّرت بيانات المستلم. حدّث الملف وحاول مجدداً.';
      final text = widget.worker
          ? invitationText(widget.user['name'], data, attach: attach)
          : 'هلا ${widget.user["name"]}، هذه بيانات دخولك لتطبيق سِجلّ $role\nاسم المستخدم  ${data["username"]}\nكلمة المرور  ${data["password"]}\nاحتفظ بها لنفسك.';
      await runtime.invokeMethod('shareLogin', {
        'pkg': pkg,
        'number': phone,
        'text': text,
        'attach': attach,
      });
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted)
        setState(
          () => error = e is String
              ? e
              : 'تعذّرت المشاركة. تحقق من اتصالك وحاول مجدداً.',
        );
    } finally {
      if (attach) _events.setMethodCallHandler(null);
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: strong('مشاركة معلومات الدخول'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            strong(widget.user['name']),
            small,
            sub(
              phone.isEmpty
                  ? 'اختر جهة الاستلام بعناية عند المشاركة'
                  : isolate('+$phone'),
              teal,
            ),
            gap,
            sub(
              'تتضمن الرسالة كلمة المرور. تأكد من اسم المحادثة والرقم قبل الإرسال.',
            ),
            if (error.isNotEmpty) sub(error, red),
            gap,
            if (busy) ...[
              LinearProgressIndicator(value: progress),
              small,
              sub(label),
            ] else ...[
              if (widget.worker) ...[
                button('مشاركة مع تطبيق العامل', () => send(true)),
                small,
                sub(
                  'تحقّق من ظهور بيانات الدخول والرابط مع ملف APK في واتساب قبل الإرسال. إذا غاب الشرح، ارجع واختر مشاركة الروابط.',
                ),
                const Divider(height: 24),
                button(
                  'البيانات ورابطا الدخول والتنزيل',
                  () => send(false),
                  outline: true,
                ),
                small,
                sub(
                  'رابط الدخول لمرة واحدة خلال 30 دقيقة. إصدار رابط جديد يلغي السابق.',
                ),
              ] else ...[
                button('مشاركة مع تطبيق المدير', () => send(true)),
                link('مشاركة النص فقط', () => send(false)),
              ],
              link('إلغاء', () => Navigator.pop(c)),
            ],
          ],
        ),
      ),
    ),
  );
}
