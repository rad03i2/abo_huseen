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
  @override
  void dispose() {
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
                            : 'اطلب من المدير فتح ملفك ← الإعدادات ← دخول تطبيق العامل ← إصدار كلمة مؤقتة جديدة. أدخلها هنا ثم عيّن كلمة خاصة.',
                      ),
                    ),
                  ], main: true),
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
  const InstalledVersion(),
  panel([
    tile(
      'تحديث التطبيق',
      () => checkUpdate(c, s),
      image: 'open_file_folder',
      detail: 'البحث عن أحدث إصدار على GitHub',
    ),
  ]),
  gap,
  section('الحساب', image: 'locked_with_key'),
  panel([
    sub(isolate(s.data['username'])),
    sub('آخر تحديث • ${s.updated}'),
    tile(
      'تغيير كلمة المرور',
      () => edit(
        c,
        s,
        'تغيير كلمة المرور',
        'changePassword',
        (f) => [
          f.input('password', 'كلمة المرور الحالية', secret: true),
          f.input('next', 'كلمة جديدة • 10 أحرف على الأقل', secret: true),
          f.input('again', 'أعد إدخال الكلمة', secret: true),
        ],
        (f) {
          if (f.text('next') != f.text('again')) throw 'الكلمتان غير متطابقتين';
          return {'next': f.text('next'), 'password': f.text('password')};
        },
        save: 'حفظ وتسجيل الخروج',
      ),
    ),
    tile(
      'المساعدة',
      () => confirm(
        c,
        'سِجلّ',
        s.manager
            ? 'اختر المشروع ثم استخدم زر الإضافة. تسجيل اليوميات يثبت الأجر، ودفع الأجر يتطلب سنداً منفصلاً.'
            : 'راجع يومياتك مع المدير، وقدّم طلب تصحيح من الحركة إن كان متاحاً.',
      ),
    ),
    tile('تسجيل الخروج', s.logout),
  ]),
];
