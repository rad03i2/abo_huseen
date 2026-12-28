part of 'design_system.dart';

const _releases = 'https://github.com/rad03i2/abo_huseen/releases';
const _events = MethodChannel('iq.sijil/update_progress');

class AppRelease {
  const AppRelease(this.version, this.install);
  final String version;
  final RowData install;
}

// Both metadata sources use the same schema. Construct the URL here and
// independently check it against Android's installed package before use.
AppRelease? parseRelease(RowData release, bool manager, int installed) {
  final tag = release['tag_name'];
  final match = tag is String
      ? RegExp(r'^v([0-9]+\.[0-9]+\.[0-9]+)-build([0-9]+)$').firstMatch(tag)
      : null;
  if (match == null ||
      release['draft'] == true ||
      release['prerelease'] == true ||
      installed <= 0) {
    throw const FormatException();
  }
  final code = int.parse(match[2]!);
  if (code <= installed) return null;
  final name = manager ? 'sijil-manager.apk' : 'sijil-worker.apk';
  final assets = release['assets'];
  if (assets is! List) throw const FormatException();
  final files = assets.whereType<Map>().where((a) => a['name'] == name);
  if (files.length != 1) throw const FormatException();
  final file = files.single;
  final size = file['size'], sha = file['digest'], id = file['id'];
  if (size is! int ||
      size <= 0 ||
      size > 200 * 1024 * 1024 ||
      sha is! String ||
      !RegExp(r'^sha256:[0-9a-fA-F]{64}$').hasMatch(sha))
    throw const FormatException();
  return AppRelease(match[1]!, {
    'url': '$_releases/download/$tag/$name',
    'target': code,
    'sha': sha,
    'bytes': size,
    'asset': id is int && id > 0 ? id : 0,
  });
}

Future<RowData> _readRelease(String source) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client
        .getUrl(Uri.parse(source))
        .timeout(const Duration(seconds: 10));
    req.headers.set('User-Agent', 'Sijil-Android');
    req.headers.set('Cache-Control', 'no-cache');
    final response = await req.close().timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) throw const HttpException('release');
    final bytes = BytesBuilder(copy: false);
    await response
        .forEach((chunk) {
          if (bytes.length + chunk.length > 512 * 1024)
            throw const FormatException();
          bytes.add(chunk);
        })
        .timeout(const Duration(seconds: 12));
    final json = jsonDecode(utf8.decode(bytes.takeBytes()));
    if (json is! RowData) throw const FormatException();
    return json;
  } finally {
    client.close(force: true);
  }
}

Future<AppRelease?> findUpdate(
  bool manager, {
  Future<RowData> Function(String)? read,
  int? current,
}) async {
  final code =
      current ??
      (await runtime.invokeMapMethod<String, dynamic>('version'))?['code']
          as int?;
  if (code == null || code <= 0) throw PlatformException(code: 'version');
  final fetch = read ?? _readRelease;
  try {
    return parseRelease(
      await fetch(
        'https://api.github.com/repos/rad03i2/abo_huseen/releases/latest',
      ),
      manager,
      code,
    );
  } on Exception {
    // This file is published with the two APKs. No API quota is required.
    return parseRelease(
      await fetch('$_releases/latest/download/sijil-update.json'),
      manager,
      code,
    );
  }
}

bool _checkingUpdate = false;
Future<void> checkUpdate(BuildContext c, Session s) async {
  if (_checkingUpdate) return;
  _checkingUpdate = true;
  try {
    await showDialog<void>(
      context: c,
      barrierDismissible: false,
      builder: (_) => UpdateDialog(lookup: () => findUpdate(s.manager)),
    );
  } finally {
    _checkingUpdate = false;
  }
}

Widget updateButton(BuildContext c, Session s) => FilledButton.icon(
  style: FilledButton.styleFrom(
    backgroundColor: ocean,
    foregroundColor: Colors.white,
    minimumSize: const Size.fromHeight(58),
    shape: RoundedRectangleBorder(borderRadius: radius(19)),
  ),
  onPressed: clicked(() => checkUpdate(c, s)),
  icon: const Icon(Icons.downloading_rounded, size: 25),
  label: Text('تحديث التطبيق', style: font(17, FontWeight.w600, Colors.white)),
);

class UpdateDialog extends StatefulWidget {
  const UpdateDialog({super.key, required this.lookup});
  final Future<AppRelease?> Function() lookup;
  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  AppRelease? release;
  String phase = 'search', error = '';
  double fraction = 0;
  bool closed = false;
  @override
  void initState() {
    super.initState();
    _events.setMethodCallHandler((call) async {
      if (!mounted ||
          closed ||
          call.method != 'progress' ||
          call.arguments is! Map)
        return;
      final data = call.arguments as Map;
      final done = data['done'], total = data['total'];
      if (done is! num ||
          total is! num ||
          total <= 0 ||
          !const ['download', 'verify', 'install'].contains(data['phase']))
        return;
      setState(() {
        phase = data['phase'];
        fraction = (done / total).clamp(0.0, 1.0).toDouble();
      });
    });
    unawaited(search());
  }

  @override
  void dispose() {
    _events.setMethodCallHandler(null);
    super.dispose();
  }

  void fail(String code) {
    if (!mounted || closed) return;
    setState(() {
      phase = 'error';
      error = code;
    });
  }

  Future<void> search() async {
    try {
      final result = await widget.lookup();
      if (!mounted || closed) return;
      setState(() {
        release = result;
        phase = result == null ? 'current' : 'ready';
      });
    } on PlatformException catch (e) {
      fail(e.code);
    } on FormatException {
      fail('metadata');
    } catch (_) {
      fail('lookup');
    }
  }

  Future<void> install() async {
    if (phase != 'ready' && phase != 'error') return;
    setState(() {
      phase = 'download';
      fraction = 0;
    });
    try {
      await runtime.invokeMethod<void>('installUpdate', release!.install);
      if (mounted && !closed) setState(() => phase = 'complete');
    } on PlatformException catch (e) {
      fail(e.code);
    } catch (_) {
      fail('install');
    }
  }

  void close() {
    if (closed) return;
    closed = true;
    if (phase == 'download')
      unawaited(runtime.invokeMethod<void>('cancelUpdate').catchError((_) {}));
    Navigator.of(context).pop();
  }

  Future<void> browser() async {
    try {
      await runtime.invokeMethod<void>('openUpdate');
      if (mounted) close();
    } catch (_) {
      fail('browser');
    }
  }

  void retry() {
    if (release != null &&
        !const [
          'metadata',
          'integrity',
          'source',
          'version',
          'archive',
        ].contains(error)) {
      unawaited(install());
    } else {
      setState(() {
        phase = 'search';
        release = null;
      });
      unawaited(search());
    }
  }

  String get problem => switch (error) {
    'network' || 'lookup' => 'تعذّر الاتصال بخدمة التحديث.',
    'tls' => 'تعذّر إنشاء اتصال آمن. تحقّق من وقت الجهاز وشبكته.',
    'space' => 'المساحة غير كافية. حرّر بعض المساحة وحاول مجددًا.',
    'storage' => 'تعذّر حفظ الملف على الجهاز.',
    'metadata' || 'source' => 'تعذّر التحقق من مصدر التحديث.',
    'archive' || 'integrity' => 'ملف التحديث غير سليم. أعد تنزيله.',
    'signature' =>
      'توقيع التحديث لا يطابق نسختك. أُوقف التثبيت لحماية بياناتك.',
    'package' => 'ملف التحديث يخصّ تطبيقًا آخر.',
    'version' => 'رقم الإصدار غير مطابق.',
    'permission' => 'اسمح بتثبيت التطبيقات من سِجلّ في إعدادات الجهاز.',
    'installer' => 'تعذّر فتح مثبّت التطبيقات.',
    'browser' => 'تعذّر فتح المتصفح.',
    'install' || 'saved' => 'التحديث محفوظ وجاهز للتثبيت.',
    'busy' => 'هناك تحديث قيد التنفيذ.',
    _ => 'لم يكتمل التحديث.',
  };

  @override
  Widget build(BuildContext context) {
    final download = phase == 'download',
        ready = phase == 'ready',
        failed = phase == 'error';
    final done = phase == 'complete' || phase == 'current';
    final working = ['search', 'verify', 'install'].contains(phase);
    final text = switch (phase) {
      'search' => 'جارٍ البحث عن تحديث',
      'ready' => 'يتوفر تحديث',
      'download' => 'جارٍ التنزيل',
      'verify' => 'جارٍ التحقق',
      'install' => 'بانتظار التثبيت',
      'current' => 'لديك أحدث إصدار',
      'complete' => 'تم التحديث',
      _ => problem,
    };
    final tone = failed ? amber : teal;
    final pct = '${(fraction * 100).toStringAsFixed(2)}%';
    return PopScope(
      canPop: !download && phase != 'verify' && phase != 'install',
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: radius(30)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 356),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 28, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: SizedBox.square(
                      key: ValueKey(phase),
                      dimension: download ? 122 : 76,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: tone.withValues(alpha: .065),
                              ),
                            ),
                          ),
                          if (working || download)
                            Positioned.fill(
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(end: fraction),
                                duration: const Duration(milliseconds: 170),
                                builder: (_, v, _) => CircularProgressIndicator(
                                  value: download ? v : null,
                                  strokeWidth: download ? 7 : 4,
                                  strokeCap: StrokeCap.round,
                                  backgroundColor: const Color(0xffdceeea),
                                  color: teal,
                                  semanticsLabel: text,
                                ),
                              ),
                            ),
                          if (download)
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  pct,
                                  textDirection: TextDirection.ltr,
                                  style: font(29, FontWeight.w700, ocean),
                                ),
                              ),
                            )
                          else
                            Icon(
                              switch (phase) {
                                'search' => Icons.manage_search_rounded,
                                'verify' => Icons.verified_user_outlined,
                                'current' || 'complete' => Icons.check_rounded,
                                'error' => Icons.info_outline_rounded,
                                _ => Icons.downloading_rounded,
                              },
                              size: 37,
                              color: tone,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    text,
                    textAlign: TextAlign.center,
                    style: font(failed ? 17 : 21, FontWeight.w700, ocean),
                  ),
                ),
                if (ready) ...[
                  small,
                  Center(
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: badge(release!.version),
                    ),
                  ),
                ],
                if (phase != 'verify' && phase != 'install') ...[
                  const SizedBox(height: 20),
                  if (ready) button('تنزيل وتثبيت', install),
                  if (failed)
                    button(
                      error == 'saved' || error == 'install'
                          ? 'تثبيت'
                          : 'إعادة المحاولة',
                      retry,
                    ),
                  if (failed &&
                      const ['lookup', 'network', 'installer'].contains(error))
                    link('التنزيل عبر المتصفح', browser),
                  if (done)
                    button('حسنًا', close)
                  else
                    link(failed ? 'إغلاق' : 'إلغاء', close),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
