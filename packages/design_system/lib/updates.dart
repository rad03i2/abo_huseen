part of 'design_system.dart';

// The same release contains both applications. Only install the file matching
// this APK's role, after native SHA-256, package, version and signature checks.
bool _checkingUpdate = false;
Future<void> checkUpdate(BuildContext c, Session s) async {
  if (_checkingUpdate) return;
  _checkingUpdate = true;
  final nav = Navigator.of(c, rootNavigator: true);
  DialogRoute<void>? progress;
  const bridge=MethodChannel('iq.sijil/update_progress');
  final state=ValueNotifier<RowData>({'phase':'search','done':0,'total':0});
  bridge.setMethodCallHandler((call) async {
    if(call.method=='progress'&&call.arguments is Map)state.value=Map<String,dynamic>.from(call.arguments as Map);
  });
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
          title:Text('تحديث سجل',style:font(20,FontWeight.w700)),
          content:ValueListenableBuilder<RowData>(valueListenable:state,builder:(_,v,__){
            final phase=v['phase'];
            final done=(v['done'] as num? ?? 0).toDouble(),total=(v['total'] as num? ?? 0).toDouble();
            final fraction=total>0?(done/total).clamp(0.0,1.0).toDouble():null;
            final status=phase=='download'?'جارٍ تنزيل الإصدار الجديد':phase=='verify'?'التحقق من سلامة الملف والتوقيع':phase=='install'?'أكمل التثبيت في شاشة Android':label;
            return Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text(status,style:font(15,FontWeight.w600)),gap,
              LinearProgressIndicator(value:phase=='search'?null:fraction,minHeight:9,borderRadius:radius(8),color:teal,backgroundColor:soft),
              small,
              if(fraction!=null)pair(sub('${(done/1000000).toStringAsFixed(1)} / ${(total/1000000).toStringAsFixed(1)} MB'),strong('${(fraction*100).floor()}%')),
              if(phase=='install')sub('اكتمل التنزيل والتحقق؛ التثبيت النهائي يتولاه النظام.'),
            ]);
          }),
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
    state.value={'phase':'download','done':0,'total':asset['size']};
    showProgress('جارٍ تنزيل التحديث والتحقق منه…');
    await runtime.invokeMethod<void>('installUpdate', {
      'url': asset['browser_download_url'],
      'sha': asset['digest'],
      'target': latest,
      'bytes': asset['size'],
    });
    closeProgress();
    if(c.mounted) message(c,'تم استلام نتيجة التثبيت من Android');
  } on PlatformException catch(e) {
    closeProgress();
    if(c.mounted) message(c,e.message??'تعذّر تثبيت التحديث');
  } catch(e) {
    closeProgress();
    if(c.mounted) message(c,e is String?e:'تعذر البحث عن التحديث، حاول مجدداً');
  } finally {
    closeProgress();
    bridge.setMethodCallHandler(null);
    // Dialog routes can retain listeners until the closing overlay is removed.
    final notifier=state;Future<void>.delayed(const Duration(milliseconds:500),notifier.dispose);
    _checkingUpdate = false;
  }
}

class InstalledVersion extends StatefulWidget {
  const InstalledVersion({super.key});
  @override State<InstalledVersion> createState()=>_InstalledVersionState();
}
class _InstalledVersionState extends State<InstalledVersion> {
  late final Future<List<dynamic>> info=Future.wait([
    runtime.invokeMapMethod<String,dynamic>('version').catchError((_)=>null),
    runtime.invokeMethod<String>('installStatus').catchError((_)=>null),
  ]);
  @override Widget build(BuildContext c)=>FutureBuilder<List<dynamic>>(future:info,builder:(_,snapshot){
    final v=snapshot.data?.first;
    if(v is! Map)return const SizedBox.shrink();
    return Padding(padding:const EdgeInsets.only(bottom:10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      sub('الإصدار المثبّت ${v['name']} • البناء ${v['code']}'),
      if(snapshot.data!.last!=null) sub('${snapshot.data!.last}',teal),
    ]));
  });
}
