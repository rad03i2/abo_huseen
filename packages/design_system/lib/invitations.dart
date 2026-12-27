part of 'design_system.dart';

const workerEntry =
    'https://btoljimrgvjwnynahrzk.supabase.co/functions/v1/sijil/open#';
const _intentEntry = 'sijil-worker://login/#';
const _inviteChannel = MethodChannel('iq.sijil/invite');
final _codePattern = RegExp(r'^[a-f0-9]{48}$');

String? workerCode(String value) {
  final input = value.trim();
  for (final prefix in [workerEntry, _intentEntry]) {
    if (!input.startsWith(prefix)) continue;
    final code = input.substring(prefix.length);
    if (_codePattern.hasMatch(code)) return code;
  }
  return null;
}

String invitationText(String name, RowData data, {required bool attach}) {
  final code = data['code'];
  if (code is! String || !_codePattern.hasMatch(code)) {
    throw 'تعذّر إنشاء رابط الدخول';
  }
  if (attach) {
    return [
      'تطبيق العامل • $name',
      'اسم المستخدم  ${data["username"]}',
      'كلمة المرور  ${data["password"]}',
      'بعد التثبيت، اضغط للدخول مرة واحدة خلال 30 دقيقة',
      '$workerEntry$code',
    ].join('\n');
  }
  return [
    'هلا $name، هذه بيانات دخولك لتطبيق العامل',
    'تنزيل التطبيق',
    '$_releases/latest/download/sijil-worker.apk',
    '',
    'بعد التثبيت اضغط للدخول مرة واحدة خلال 30 دقيقة',
    '$workerEntry$code',
    'إذا لم يفتح التطبيق، انسخ الرابط واختر «لصق رابط الدخول» من زر الباركود.',
    '',
    'اسم المستخدم  ${data["username"]}',
    'كلمة المرور  ${data["password"]}',
    'احتفظ بالرسالة لنفسك ولا تعِد توجيهها.',
  ].join('\n');
}

class _WorkerQr extends StatefulWidget {
  const _WorkerQr(this.s, this.user);
  final Session s;
  final RowData user;

  @override
  State<_WorkerQr> createState() => _WorkerQrState();
}

class _WorkerQrState extends State<_WorkerQr> {
  late final epoch = widget.s.generation;
  late final project = widget.s.project['id'];
  late final phone = whatsappNumber(widget.user['phone']);
  String error = '', linkValue = '';
  Uint8List? bytes;
  bool loading = false;
  Timer? timer;
  int remaining = 0;
  bool get current =>
      mounted &&
      epoch == widget.s.generation &&
      project == widget.s.project['id'];

  @override
  void initState() {
    super.initState();
    unawaited(generate());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> generate() async {
    if (loading || !current) return;
    timer?.cancel();
    setState(() {
      bytes = null;
      loading = true;
      error = '';
    });
    try {
      final data = await widget.s.call({
        'action': 'workerInvite',
        'project': project,
        'args': {'worker': widget.user['id'], 'qr': true},
      });
      if (!current) return;
      if (data['username'] != widget.user['username'] ||
          whatsappNumber(data['phone']) != phone) {
        throw 'تغيّرت بيانات العامل. حدّث الملف وحاول مجدداً.';
      }
      linkValue = '$workerEntry${data["code"]}';
      if (workerCode(linkValue) == null) throw 'تعذّر إنشاء الباركود';
      final png = await runtime.invokeMethod<Uint8List>('invitePng', linkValue);
      if (!current || png == null) throw 'تعذّر تجهيز صورة الباركود';
      bytes = png;
      final start = Stopwatch()..start();
      remaining = 30;
      timer = Timer.periodic(const Duration(seconds: 1), (t) {
        final minutes = 30 - start.elapsed.inMinutes;
        if (!current || minutes <= 0) {
          t.cancel();
          if (mounted)
            setState(() {
              bytes = null;
              error = 'انتهت صلاحية الباركود';
            });
        } else if (remaining != minutes) {
          setState(() => remaining = minutes);
        }
      });
    } catch (e) {
      error = e is String ? e : 'تعذّر إنشاء الباركود. حاول مجدداً.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> share() async {
    if (!current || bytes == null || loading) return;
    try {
      await runtime.invokeMethod('shareLogin', {
        'number': phone,
        'png': bytes,
        'text':
            'باركود دخول ${widget.user["name"]} • للاستخدام مرة واحدة\n$linkValue',
      });
    } catch (_) {
      if (mounted) setState(() => error = 'تعذّرت مشاركة الصورة.');
    }
  }

  @override
  Widget build(BuildContext c) => AlertDialog(
    title: strong('باركود دخول ${widget.user["name"]}'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (loading) const LinearProgressIndicator(),
          if (bytes != null) ...[
            Image.memory(
              bytes!,
              width: 256,
              height: 256,
              filterQuality: FilterQuality.none,
              semanticLabel: 'باركود الدخول',
            ),
            small,
            sub('لمرة واحدة • الوقت المتبقي نحو $remaining دقيقة', teal),
            sub('شاركه مع هذا العامل فقط. فتح باركود جديد يلغي السابق.'),
            if (phone.isNotEmpty) strong(isolate('+$phone')),
            gap,
            button('مشاركة صورة الباركود', share),
          ],
          if (error.isNotEmpty) sub(error, red),
          if (!loading) link('إنشاء باركود جديد', generate),
          link('إغلاق', () => Navigator.pop(c)),
        ],
      ),
    ),
  );
}

Future<String?> _scanSource(BuildContext c) => showModalBottomSheet<String>(
  context: c,
  showDragHandle: true,
  useSafeArea: true,
  builder: (sheet) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          strong('تسجيل الدخول بالباركود'),
          small,
          for (final option in [
            ('camera', Icons.qr_code_scanner_rounded, 'فتح الكاميرا'),
            (
              'gallery',
              Icons.photo_library_outlined,
              'اختيار صورة من الاستديو',
            ),
            ('paste', Icons.content_paste_rounded, 'لصق رابط الدخول'),
          ])
            ListTile(
              leading: Icon(option.$2, color: teal),
              title: Text(option.$3),
              onTap: () => Navigator.pop(sheet, option.$1),
            ),
        ],
      ),
    ),
  ),
);
