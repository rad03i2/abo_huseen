part of 'design_system.dart';

final _portraits = <String, Uint8List>{};
Widget profilePhoto(String source, double size) {
  Widget fallback() => Icon(Icons.account_circle, size: size, color: teal);
  try {
    final bytes = _portraits.remove(source) ?? base64Decode(source);
    _portraits[source] = bytes;
    if (_portraits.length > 64) _portraits.remove(_portraits.keys.first);
    return ClipOval(
      child: Image.memory(
        bytes,
        gaplessPlayback: true,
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
      final entries = await runtime.invokeListMethod<dynamic>('contacts') ?? [];
      if (!f.c.mounted) return;
      var search = '';
      final phone = await showModalBottomSheet<String>(
        context: f.c,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, set) {
            final list = entries
                .where(
                  (e) =>
                      e['name'].toString().toLowerCase().contains(search) ||
                      e['number']
                          .toString()
                          .replaceAll(' ', '')
                          .contains(search),
                )
                .toList();
            return Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: SizedBox(
                height: MediaQuery.sizeOf(ctx).height * .67,
                child: Column(
                  children: [
                    strong('جهات الاتصال'),
                    gap,
                    TextField(
                      onChanged: (v) =>
                          set(() => search = v.trim().toLowerCase()),
                      decoration: const InputDecoration(
                        hintText: 'ابحث بالاسم أو الرقم',
                        prefixIcon: Icon(Icons.search_rounded),
                      ),
                    ),
                    Expanded(
                      child: list.isEmpty
                          ? Center(child: sub('لا توجد نتائج'))
                          : ListView.builder(
                              itemCount: list.length,
                              itemBuilder: (c, i) {
                                final e = list[i];
                                return ListTile(
                                  leading: const CircleAvatar(
                                    child: Icon(Icons.person_outline),
                                  ),
                                  title: Text(e['name']),
                                  subtitle: Text(
                                    e['number'],
                                    textDirection: TextDirection.ltr,
                                    textAlign: TextAlign.right,
                                  ),
                                  onTap: () => Navigator.pop(c, e['number']),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
      if (phone != null && f.c.mounted) f.put('phone', phone);
    } catch (_) {
      if (f.c.mounted)
        message(f.c, 'اسمح بالوصول لجهات الاتصال أو اكتب الرقم يدويًا.');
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

bool managesTeam(Session s) =>
    s.data['supervisor'] != true || ['full', 'team'].contains(s.data['grant']);
const _rights = {
  'attendance': 'الحضور والتسعير',
  'payments': 'دفعات العمال والطلبات',
  'workers': 'إدارة بيانات العمال',
  'work': 'الأعمال والأسعار',
  'ledger': 'محاسبة الموقع والإقفال',
};
const _levels = {
  'team': 'كامل عدا إدارة المشرفين',
  'full': 'كامل مع إدارة المشرفين',
  'limited': 'محدد',
};
List<Widget> _grantFields(Draft f) => [
  f.select('grant', 'الصلاحيات', _levels),
  if (f.v['grant'] == 'limited') ...[
    sub('يستطيع عرض بيانات الموقع والمراسلة. اختر إجراءات التعديل المسموحة.'),
    for (final e in _rights.entries) f.toggle(e.key, e.value),
  ],
];
RowData _grantData(Draft f) => {
  'grant': f.v['grant'],
  'permissions': [
    for (final k in _rights.keys)
      if (f.v[k] == true) k,
  ],
};
void supervisorList(BuildContext c, Session s) {
  page(c, 'المشرفون', (x, _) {
    final users = rows(s.data['supervisors']);
    final admin = s.data['supervisor'] != true || s.data['grant'] == 'full';
    final projects = rows(s.data['projects']);
    return [
      panel([
        ListTile(
          leading: const Icon(Icons.forum_rounded, color: teal),
          title: strong('مجموعة المشرفين'),
          subtitle: sub(s.project['name'] ?? ''),
          onTap: () => openCommunication(x, s, true, staff: true),
        ),
      ]),
      gap,
      if (admin)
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
                secret: false,
              ),
              f.input('phone', 'رقم الهاتف'),
              phoneControl(f),
              section('مواقع العمل المتاحة', image: 'building_construction'),
              for (final p in projects) f.toggle(p['id'], p['name']),
              ..._grantFields(f),
            ],
            (f) => {
              for (final k in ['username', 'password', 'phone', 'display'])
                k: f.text(k),
              ..._grantData(f),
              'sites': [
                for (final p in projects)
                  if (f.v[p['id']] == true) p['id'],
              ],
            },
            initial: {s.project['id']: true, 'grant': 'team'},
            review: (f) => 'تأكيد إضافة ${f.text("display")} كمشرف؟',
            save: 'حفظ المشرف',
          ),
        ),
      if (admin && users.isEmpty) empty('لم تضف مشرفين بعد'),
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
          small,
          button(
            'مشاركة الصلاحيات',
            () => edit(
              x,
              s,
              'صلاحيات ${u['name']}',
              'setGrant',
              _grantFields,
              (f) => {'username': u['username'], ..._grantData(f)},
              initial: {
                'grant': _levels.containsKey(u['grant'])
                    ? u['grant']
                    : 'limited',
                for (final k in _rights.keys)
                  k: (u['permissions'] ?? []).contains(k),
              },
              review: (f) =>
                  'ستتغير الصلاحيات وسيحتاج المشرف لتسجيل الدخول مجددًا.',
              save: 'حفظ الصلاحيات',
            ),
            outline: true,
          ),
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
  Future<AppRelease?> Function(bool manager)? releaseLookup,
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
          builder: (_) => _ShareAccess(s, u, target, worker, releaseLookup),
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
  const _ShareAccess(
    this.s,
    this.user,
    this.target,
    this.worker,
    this.releaseLookup,
  );
  final Session s;
  final RowData user, target;
  final bool worker;
  final Future<AppRelease?> Function(bool manager)? releaseLookup;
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
    if (widget.worker && phone.isEmpty) {
      setState(() => error = 'أضف رقم هاتف صحيحاً للعامل أولاً.');
      return;
    }
    final recipient = phone;
    final s = widget.s, epoch = s.generation, project = s.project['id'];
    final pkg = widget.worker ? 'iq.sijil.worker' : 'iq.sijil.manager';
    setState(() {
      busy = true;
      error = '';
      progress = null;
      label = attach ? 'التحقق من أحدث إصدار…' : 'تجهيز بيانات الدخول…';
    });
    try {
      if (attach) {
        final release =
            await (widget.releaseLookup?.call(!widget.worker) ??
                findUpdate(!widget.worker, current: 1));
        if (release == null) throw const FormatException();
        if (!mounted) return;
        _events.setMethodCallHandler((call) async {
          if (call.method == 'shareProgress' && mounted) {
            final a = call.arguments;
            setState(() {
              progress = (a['done'] as num) / (a['total'] as num);
              label = a['phase'] == 'verify'
                  ? 'التحقق من التوقيع…'
                  : 'تنزيل التطبيق • ${(progress! * 100).toStringAsFixed(2)}٪';
            });
          }
        });
        setState(() => label = 'تجهيز نسخة ${release.version}');
        await runtime.invokeMethod('prepareShare', {
          ...release.install,
          'pkg': pkg,
        });
        if (!mounted || epoch != s.generation || project != s.project['id'])
          return;
        final latest = s.workers
            .where((w) => w['id'] == widget.user['id'])
            .firstOrNull;
        if (widget.worker &&
            latest != null &&
            whatsappNumber(latest['phone']) != recipient) {
          throw 'تغيّر رقم العامل. افتح ملفه مجدداً.';
        }
        await runtime.invokeMethod('shareLogin', {
          'pkg': pkg,
          'number': recipient,
          'attach': true,
        });
        if (mounted) Navigator.pop(context);
        return;
      }
      if (!mounted || epoch != s.generation || project != s.project['id'])
        return;
      final data = await s.call({
        'action': widget.worker ? 'workerInvite' : 'supervisorInvite',
        'project': project,
        'args': {...widget.target, if (widget.worker) 'qr': false},
      });
      if (!mounted || epoch != s.generation || project != s.project['id'])
        return;
      if (whatsappNumber(data['phone']) != recipient ||
          data['username'] != widget.user['username'])
        throw 'تغيّرت بيانات المستلم. حدّث الملف وحاول مجدداً.';
      final text = invitationText(
        widget.user['name'],
        data,
        manager: !widget.worker,
      );
      await runtime.invokeMethod('shareLogin', {
        'pkg': pkg,
        'number': recipient,
        'text': text,
        'attach': attach,
      });
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted)
        setState(
          () => error = e is String
              ? e
              : e is PlatformException && e.code == 'whatsapp'
              ? 'تعذّر فتح واتساب. تأكد من تثبيته ثم حاول مجدداً.'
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
    child: Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (error.isNotEmpty) ...[sub(error, red), gap],
            if (busy) ...[
              LinearProgressIndicator(value: progress),
              small,
              sub(label),
            ] else ...[
              button(
                widget.worker ? 'مشاركة تطبيق العامل' : 'مشاركة تطبيق المدير',
                () => send(true),
              ),
              gap,
              button('مشاركة بيانات الدخول', () => send(false), outline: true),
            ],
          ],
        ),
      ),
    ),
  );
}
