part of 'design_system.dart';

class Login extends StatefulWidget {
  const Login(this.s, {super.key});
  final Session s;
  @override
  State<Login> createState() => _Login();
}

class _Login extends State<Login> {
  final name = TextEditingController(),
      password = TextEditingController(),
      next = TextEditingController(),
      again = TextEditingController();
  bool hidden = true, busy = false, activating = false;
  String error = '';
  bool get acceptsInvite => !demo && !widget.s.manager;
  @override
  void initState() {
    super.initState();
    if (!demo) {
      _inviteChannel.setMethodCallHandler((call) async {
        if (call.method == 'available') await takeLink();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => takeLink());
    }
  }

  Future<void> takeLink() async {
    if (!mounted || busy || widget.s.active) return;
    try {
      final link = await _inviteChannel.invokeMethod<String>('take');
      if (link != null && mounted) await useInvite(link);
    } on MissingPluginException {
      // Other platforms still support password login.
    } on PlatformException {
      if (mounted) setState(() => error = 'جرّب لصق الرابط من زر الباركود');
    }
  }

  Future<void> scan() async {
    if (busy) return;
    final source = await _scanSource(context);
    if (!mounted || source == null || busy) return;
    try {
      final link = source == 'paste'
          ? (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? ''
          : await runtime.invokeMethod<String>('scanInvite', source);
      if (!mounted || link == null) return;
      if (source == 'paste') {
        final links = link
            .split(RegExp(r'\s+'))
            .where((part) => workerCode(part) != null);
        await useInvite(links.length == 1 ? links.single : '');
      } else {
        await useInvite(link);
      }
    } catch (_) {
      if (mounted)
        setState(
          () => error = source == 'camera'
              ? 'اسمح للكاميرا بالعمل أو اختر صورة من الاستديو.'
              : 'لم نتمكن من قراءة الباركود. اختر صورة واضحة وكاملة.',
        );
    }
  }

  Future<void> useInvite(String value) async {
    if (busy || widget.s.active) return;
    final code = widget.s.manager ? managerCode(value) : workerCode(value);
    if (code == null) {
      setState(() => error = 'رابط الدخول غير صالح لهذا التطبيق.');
      return;
    }
    setState(() {
      busy = true;
      error = '';
    });
    try {
      if (!await confirm(
            context,
            widget.s.manager ? 'دخول سريع للمشرف' : 'دخول سريع للعامل',
            'تابع فقط إذا استلمت الدعوة من مديرك وكانت مخصّصة لك.',
            ok: 'دخول',
          ) ||
          !mounted)
        return;
      await widget.s.loginInvite(code);
    } catch (e) {
      error = e is String ? e : disconnected;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    if (!demo) _inviteChannel.setMethodCallHandler(null);
    for (final x in [name, password, next, again]) {
      x.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    setState(() {
      error = '';
      busy = true;
    });
    try {
      if (name.text.trim().isEmpty || password.text.isEmpty)
        throw 'أدخل اسم المستخدم وكلمة المرور';
      if (activating && next.text != again.text) throw 'الكلمتان غير متطابقتين';
      final success = await widget.s.login(
        name.text,
        password.text,
        activating ? next.text : null,
      );
      if (!success) activating = true;
    } catch (e) {
      error = e is String ? e : disconnected;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final manager = widget.s.manager;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 490),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      art(manager ? 'role_manager' : 'role_worker', 70),
                      const SizedBox(width: 16),
                      Expanded(
                        child: title(manager ? 'دخول المدير' : 'دخول العامل'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  panel([
                    title(activating ? 'اختر كلمة مرور خاصة' : 'أهلاً بعودتك'),
                    sub(
                      activating
                          ? 'عشرة أحرف على الأقل'
                          : manager
                          ? 'تابع الشغل والدفعات من مكان واحد'
                          : 'راجع يومياتك وحسابك',
                    ),
                    gap,
                    if (!activating) field('اسم المستخدم', name),
                    field(
                      activating ? 'كلمة المرور الجديدة' : 'كلمة المرور',
                      activating ? next : password,
                      secret: hidden,
                      last: !activating,
                      submit: activating ? null : submit,
                      suffix: iconButton(
                        hidden ? 'إظهار' : 'إخفاء',
                        hidden
                            ? FluentIcons.eye_24_regular
                            : FluentIcons.eye_off_24_regular,
                        () => setState(() => hidden = !hidden),
                      ),
                    ),
                    if (activating)
                      field(
                        'تأكيد كلمة المرور',
                        again,
                        secret: true,
                        last: true,
                        submit: submit,
                      ),
                    if (error.isNotEmpty) sub(error, red),
                    small,
                    button(
                      busy
                          ? 'جارٍ التحقق…'
                          : activating
                          ? 'تفعيل الحساب'
                          : 'تسجيل الدخول',
                      busy ? null : submit,
                    ),
                    if (acceptsInvite && !activating) ...[
                      small,
                      OutlinedButton.icon(
                        onPressed: clicked(busy ? null : scan),
                        icon: const Icon(Icons.qr_code_scanner_rounded),
                        label: const Text('تسجيل الدخول بالباركود'),
                      ),
                    ],
                    link(
                      'أحتاج مساعدة',
                      () => confirm(
                        c,
                        'استعادة الدخول',
                        manager
                            ? const String.fromEnvironment(
                                'MANAGER_HELP',
                                defaultValue:
                                    'راجع مالك المشروع لإعادة تفعيل حسابك عبر القناة الموثوقة.',
                              )
                            : 'اطلب من المدير فتح ملفك ومشاركة معلومات الدخول معك.',
                      ),
                    ),
                  ], main: true),
                  if (!demo &&
                      !activating &&
                      Theme.of(c).platform == TargetPlatform.android) ...[
                    gap,
                    updateButton(c, widget.s),
                  ],
                  if (demo && !activating) ...[
                    gap,
                    panel([
                      sub('تجربة • بيانات مؤقتة', amber),
                      strong('تعبئة بيانات التجربة'),
                      Wrap(
                        children: [
                          for (final x
                              in manager
                                  ? [
                                      (
                                        'المدير',
                                        'manager.test',
                                        'Demo-Mgr-481!',
                                      ),
                                    ]
                                  : [
                                      (
                                        'ماهر',
                                        'maher.test',
                                        'Demo-Worker-482!',
                                      ),
                                      ('طه', 'taha.test', 'Demo-Worker-483!'),
                                    ])
                            link(x.$1, () {
                              name.text = x.$2;
                              password.text = x.$3;
                            }),
                        ],
                      ),
                    ]),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

List<Widget> account(BuildContext c, Session s) => [
  if (!demo) ...[
    panel([
      section('إشعارات الهاتف', image: 'alarm_clock'),
      sub(
        'تنبيهات الحساب ورسائل المجموعة تصل من دون إبقاء التطبيق مفتوحاً. تبقى التفاصيل محفوظة في جرس الإشعارات.',
      ),
      tile('تفعيل الإشعارات على هذا الهاتف', () async {
        try {
          await runtime.invokeMethod<void>('pushToggle', true);
          if (c.mounted)
            message(c, 'تم طلب ربط الهاتف. يحتاج التسجيل إلى الإنترنت.');
        } catch (_) {
          if (c.mounted)
            message(c, 'اسمح بالإشعارات في إعدادات الهاتف ثم حاول مجدداً.');
        }
      }),
      if (Theme.of(c).platform == TargetPlatform.android) ...[
        tile(
          'اختبار صوت الإشعار',
          () async {
            try {
              final status = await runtime.invokeMethod<String>(
                'testNotification',
              );
              if (!c.mounted) return;
              message(c, switch (status) {
                'sent' =>
                  'طُلب تنبيه تجريبي. إذا لم تسمع النغمة، راجع مستوى صوت الإشعارات ووضع عدم الإزعاج.',
                'silent' =>
                  'قناة الإشعارات صامتة. يمكنك تغيير الصوت من الإعدادات.',
                'blocked' => 'قناة الإشعارات محظورة في إعدادات الهاتف.',
                _ =>
                  'فعّل إشعارات هذا الهاتف واسمح بها في إعدادات النظام أولاً.',
              });
            } catch (_) {
              if (c.mounted) message(c, 'تعذّر اختبار الإشعار على هذا الهاتف.');
            }
          },
          detail: 'اختبار محلي بلا إنترنت أو تغيير في الحساب',
        ),
        link('إعدادات صوت الإشعارات', () async {
          try {
            await runtime.invokeMethod<void>('notificationSettings');
          } catch (_) {
            if (c.mounted)
              message(c, 'افتح إعدادات الهاتف ثم إشعارات التطبيق.');
          }
        }),
        link('تشخيص توقف التطبيق', () async {
          String? details;
          try {
            details = await runtime.invokeMethod<String>('callHealth');
          } catch (_) {
            // Some Android builds disable access to recent process exits.
          }
          if (!c.mounted) return;
          await showDialog<void>(
            context: c,
            builder: (dialog) => AlertDialog(
              scrollable: true,
              title: const Text('تشخيص توقف التطبيق'),
              content: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SelectableText(
                    details ?? 'تعذّرت قراءة سجل أندرويد على هذا الهاتف.',
                  ),
                  gap,
                  sub(
                    'يظهر هذا الفحص على هاتفك فقط. لا يرسل بيانات أو محادثات.',
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('إغلاق'),
                ),
              ],
            ),
          );
        }),
        link('فحص إشعارات المجموعة', () => roomPreferences(c, '')),
        link('رنين المكالمات وملء الشاشة', () async {
          try {
            await runtime.invokeMethod<void>('callSettings');
          } catch (_) {
            if (c.mounted)
              message(
                c,
                'راجع إذن ملء الشاشة وإشعارات المكالمات في إعدادات الهاتف.',
              );
          }
        }),
      ],
      link('إيقاف إشعارات هذا الهاتف', () async {
        try {
          await runtime.invokeMethod<void>('pushToggle', false);
          if (c.mounted)
            message(
              c,
              'توقفت تنبيهات الهاتف. يمكنك متابعة الإشعارات داخل التطبيق.',
            );
        } catch (_) {
          if (c.mounted) message(c, 'تعذّر إيقاف الإشعارات. حاول مجدداً.');
        }
      }),
    ]),
    gap,
  ],
  gap,
  updateButton(c, s),
  const SizedBox(height: 26),
  Center(child: Text('برمجة وتصميم', style: font(13, FontWeight.w400, muted))),
  Center(
    child: Text('رضوان عبدالهادي', style: font(16, FontWeight.w600, ocean)),
  ),
];

Widget moreProfile(Session s, {RowData? worker}) {
  final name =
      worker?['name'] ?? s.data['display'] ?? s.project['owner'] ?? 'المدير';
  final specialty = worker?['specialty'] ?? worker?['profile']?['specialty'];
  final role = worker == null
      ? (s.data['supervisor'] == true ? 'مشرف' : 'مدير المشروع')
      : (specialty?.toString().trim().isNotEmpty == true ? specialty : 'عامل');
  return Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 18),
    child: Column(
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            border: Border.all(color: const Color(0xffc4dfda), width: 1.5),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0e003d42),
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: ClipOval(
            child: (s.data['photo'] as String?)?.isNotEmpty == true
                ? profilePhoto(s.data['photo'], 90)
                : worker == null
                ? ColoredBox(color: mist, child: art('role_manager', 90))
                : workerAvatar(worker, 90),
          ),
        ),
        small,
        Text(
          name,
          textAlign: TextAlign.center,
          style: font(22, FontWeight.w700, ocean),
        ),
        const SizedBox(height: 3),
        Text(
          [
            role,
            s.project['name'],
          ].whereType<String>().where((v) => v.isNotEmpty).join('  •  '),
          textAlign: TextAlign.center,
          style: font(14, FontWeight.w500, muted),
        ),
      ],
    ),
  );
}
