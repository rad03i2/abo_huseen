part of 'design_system.dart';

// The same release contains both applications. Only install the file matching
// this APK's role, after native SHA-256, package, version and signature checks.
bool _checkingUpdate = false;
Future<void> checkUpdate(BuildContext c, Session s) async {
  if (_checkingUpdate) return;
  _checkingUpdate = true;
  final nav = Navigator.of(c, rootNavigator: true);
  DialogRoute<void>? progress;
  void closeProgress() {
    final route = progress;
    progress = null;
    if (nav.mounted && route != null && route.isActive) nav.removeRoute(route);
  }
  void showProgress(String label) {
    if (!c.mounted || !nav.mounted) return;
    final route = DialogRoute<void>(
      context: c,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(children: [
            const SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3)),
            const SizedBox(width: 16),
            Expanded(child: Text(label)),
          ]),
        ),
      ),
    );
    progress = route;
    unawaited(nav.push<void>(route));
  }
  try {
    showProgress('جارٍ البحث عن أحدث إصدار…');
    final version = await runtime.invokeMapMethod<String, dynamic>('version');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    RowData release;
    try {
      final request = await client.getUrl(
        Uri.parse('https://api.github.com/repos/rad03i2/abo_huseen/releases/latest'),
      ).timeout(const Duration(seconds: 15));
      request.headers.set('User-Agent', 'Sijil-Android');
      request.headers.set('Accept', 'application/vnd.github+json');
      final response = await request.close().timeout(const Duration(seconds: 20));
      if (response.statusCode == 404) {
        closeProgress();
        if (c.mounted) message(c, 'لا يوجد إصدار أحدث منشور حالياً');
        return;
      }
      if (response.statusCode != 200) throw 'تعذّر الاتصال بإصدارات GitHub';
      release = jsonDecode(await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 15))) as RowData;
    } finally { client.close(force: true); }
    final tag = release['tag_name'].toString();
    final match = RegExp(r'^v[0-9]+\.[0-9]+\.[0-9]+-build([0-9]+)$').firstMatch(tag);
    if (match == null) throw 'تعذر التحقق من رقم إصدار سجل';
    final latest = int.parse(match.group(1)!);
    if (latest <= (version?['code'] as num? ?? 0)) {
      closeProgress();
      if (c.mounted) message(c, 'أنت تستخدم أحدث إصدار');
      return;
    }
    final name = s.manager ? 'sijil-manager.apk' : 'sijil-worker.apk';
    final asset = rows(release['assets']).where((e) => e['name'] == name).firstOrNull;
    if (asset == null || !RegExp(r'^sha256:[a-fA-F0-9]{64}$').hasMatch(asset['digest']?.toString() ?? '')) {
      throw 'ملف التحديث غير جاهز بعد';
    }
    closeProgress();
    if (!c.mounted) return;
    final approved = await confirm(
      c, 'تحديث سجل',
      'الإصدار ${version?['name']} ← $tag\n'
      'ينزّل سجل النسخة المطابقة ويتحقّق من توقيعها. إذا طلب Android إذن تثبيت التطبيقات، امنحه لسجل ثم ارجع إلى التطبيق.',
      ok:'تنزيل وتثبيت',
    );
    if (!approved || !c.mounted) return;
    showProgress('جارٍ تنزيل التحديث والتحقق منه…');
    await runtime.invokeMethod<void>('installUpdate', {
      'url': asset['browser_download_url'],
      'sha': asset['digest'],
    });
    closeProgress();
    if(c.mounted) message(c,'أكمل التثبيت في شاشة Android');
  } on PlatformException catch(e) {
    closeProgress();
    if(c.mounted) message(c,e.message??'تعذّر تثبيت التحديث');
  } catch(e) {
    closeProgress();
    if(c.mounted) message(c,e is String?e:'تعذر البحث عن التحديث، حاول مجدداً');
  } finally {
    closeProgress();
    _checkingUpdate = false;
  }
}
