import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:domain/domain.dart';

const mode = String.fromEnvironment('APP_MODE', defaultValue: 'DEMO');
const demo = mode == 'DEMO';
const endpoint = String.fromEnvironment(
  'DEMO_API_URL',
  defaultValue: 'http://127.0.0.1:8787/',
);
const url = String.fromEnvironment('SUPABASE_URL');
const publish = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
const disconnected = 'تعذر الاتصال، جرّب مجدداً';

abstract interface class Transport {
  Future<RowData> send(RowData q);
}

class Api implements Transport {
  @override
  Future<RowData> send(RowData q) async {
    if (!demo &&
        (mode != 'SUPABASE' || !url.startsWith('https://') || publish.isEmpty))
      throw 'إعدادات Supabase ناقصة، راجع إعداد البناء';
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await c.postUrl(
        Uri.parse(demo ? endpoint : '$url/functions/v1/sijil'),
      );
      req.followRedirects = false;
      req.headers.contentType = ContentType.json;
      if (!demo) req.headers.set('apikey', publish);
      req.add(utf8.encode(jsonEncode(q)));
      final response = await req.close().timeout(const Duration(seconds: 22));
      final r = jsonDecode(
        await response
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 20)),
      );
      if (response.statusCode != 200 ||
          r is! RowData ||
          r.isEmpty && q['action'] == 'read')
        throw const FormatException();
      return r;
    } catch (_) {
      throw disconnected;
    } finally {
      c.close(force: true);
    }
  }
}

const runtime = MethodChannel('iq.sijil/runtime');
abstract interface class SessionVault {
  Future<RowData?> load();
  Future<void> save(RowData data);
  Future<void> wipe();
}
class AndroidSessionVault implements SessionVault {
  @override Future<RowData?> load() async {
    final value=await runtime.invokeMethod<String>('loadSession');
    return value==null?null:jsonDecode(value) as RowData;
  }
  @override Future<void> save(RowData data) async { await runtime.invokeMethod('saveSession',jsonEncode(data)); }
  @override Future<void> wipe() async { await runtime.invokeMethod('clearSession'); }
}
class Session extends ChangeNotifier {
  Session(this.manager, {Transport? api,SessionVault? vault}) : api=api??Api(),vault=vault??(demo?null:AndroidSessionVault());
  final SessionVault? vault;
  RowData homeData={};
  RowData communication={};
  int _commSerial=0;
  bool _commBusy=false;
  int get unread => (communication['unread'] as num?)?.toInt()??0;
  int get chatUnread => (communication['chatUnread'] as num?)?.toInt()??0;
  Future<RowData> commAction(String action,{RowData args=const {},String? projectId}) async {
    if(demo) throw 'المحادثة والإشعارات متاحة في النسخة السحابية';
    final id=projectId??project['id'],epoch=generation,serial=++_commSerial;
    if(id==null||!active)throw 'اختر المشروع أولاً';
    final result=await call({'action':action,'project':id,'args':args});
    if(epoch==generation&&!_disposed&&id==project['id']&&serial==_commSerial&&args['beforeMessage']==null&&args['beforeNotice']==null){
      if (result['project'] == id &&
          result['username'] == auth['username'] &&
          result['notices'] is List) {
        unawaited(
          runtime.invokeMethod<void>('observeInbox', {
            'project': id,
            'username': result['username'],
            'notices': result['notices'],
          }).catchError((_) {}),
        );
      }
      communication=result;_tell();
    }
    return result;
  }
  Future<void> refreshCommunication() async {
    if(demo||!active||_paused||_disposed||_commBusy||project['id']==null)return;
    _commBusy=true;
    try{await commAction('comm');}catch(_){}finally{_commBusy=false;}
  }
  String? refreshToken;
  bool restoring=false,_restoreRunning=false,_restored=false,_disposed=false, _homeBusy=false;
  Future<bool>? _renewal;
  bool _paused = false, _polling = false;
  int _refreshInFlight = 0;
  int periodChoice=0;
  final Set<String> availableMonths={};
  String? _monthProject;
  int? _monthVersion;
  void effect(String sound) { if(_disposed)return; unawaited(runtime.invokeMethod<void>('sound',sound).catchError((_){})); }
  void _tell() { if(!_disposed)notifyListeners(); }
  Future<void> _persist() async {
    if(vault==null)return;
    await vault!.save({'auth':auth,'refreshToken':refreshToken,'project':project['id'],'url':url,'key':publish,'manager':manager});
  }
  Future<void> restore() async {
    if(vault==null || _restoreRunning || _restored)return;
    final epoch=generation;
    _restoreRunning=true;restoring=true;_tell();
    try {
      final saved=await vault!.load();
      if(epoch!=generation||_disposed)return;
      if(saved==null){_restored=true;return;}
      auth=(saved['auth'] as Map?)?.cast<String,dynamic>()??{};
      refreshToken=saved['refreshToken'] as String?;
      if(auth.isEmpty){_restored=true;return;}
      // Upgrade the earlier encrypted password-based vault once; thereafter
      // store only the revocable rotating session credentials.
      if(refreshToken==null && saved['credentials'] is Map) {
        final old=(saved['credentials'] as Map).cast<String,dynamic>();
        final result=await api.send({'action':'login','role':manager?'manager':'worker','remember':true,'args':old});
        if(epoch!=generation||_disposed)return;
        if(result['token']==null || result['refreshToken']==null){if(result['error']==null||result['error']?.toString().contains('اسم المستخدم')==true){clear();return;}throw disconnected;}
        refreshToken=result.remove('refreshToken') as String;
        auth=result;
        await _persist();
      }
      try {
        await refresh(start:baghdad,end:baghdad,projectId:saved['project']);
      }catch(e){
        if(e!='لا صلاحية للمشروع'||epoch!=generation)rethrow;
        await refresh(start:baghdad,end:baghdad);
      }
      if(epoch!=generation||_disposed)return;
      _restored=true;await _persist();_start();
      if(!demo)unawaited(runtime.invokeMethod<void>('notificationsPermission').catchError((_){}));
    } catch(e) {
      if(epoch!=generation||_disposed)return;
      if(e==disconnected || !e.toString().startsWith('انتهت الجلسة')){offline=true;return;}
      if(active)clear();
      _restored=true;
    } finally {
      _restoreRunning=false;restoring=!_restored;_tell();
    }
  }
  Future<bool> _renew() => _renewal??=_renewNow().whenComplete(()=>_renewal=null);
  Future<bool> _renewNow() async {
    final n=generation;
    if(vault!=null) {
      final latest=await vault!.load();
      if(n!=generation||_disposed)return false;
      if(latest?['auth']?['username']==auth['username'] &&
          latest?['refreshToken']!=null && latest?['refreshToken']!=refreshToken){
        auth=(latest!['auth'] as Map).cast<String,dynamic>();
        refreshToken=latest['refreshToken'] as String;
        heartbeat?.cancel(); final old=channel; channel=null; unawaited(old?.close());
        unawaited(subscribe());
        return true;
      }
    }
    if(refreshToken==null)return false;
    final result=await api.send({'action':'renew','username':auth['username'],'refreshToken':refreshToken});
    if(n!=generation||_disposed)return false;
    if(result['token']==null){
      if(result['error']?.toString().startsWith('انتهت الجلسة')==true){clear();return false;}
      throw disconnected;
    }
    refreshToken=result.remove('refreshToken') as String?;
    auth=result;
    heartbeat?.cancel();final old=channel;channel=null;unawaited(old?.close());
    try{await _persist();}catch(_){}
    unawaited(subscribe());
    return true;
  }
  void _start(){
    timer?.cancel();
    if (_disposed || _paused || !active) return;
    unawaited(subscribe());
    timer=Timer.periodic(const Duration(seconds:12),(_)async{
      if(!active||_paused||_disposed||_polling||_refreshInFlight>0)return;
      _polling=true;
      final epoch=generation;
      unawaited(subscribe());
      try{
        final x=await call({'action':'version'});
        if(_disposed||_paused||epoch!=generation||_refreshInFlight>0)return;
        if(offline||x['version']!=data['version']||today!=baghdad)await retry();
        else if(!manager&&homeData.isEmpty)await refreshHome();
        unawaited(refreshCommunication());
      }catch(_){}finally{_polling=false;}
    });
  }
  Future<void> refreshHome() async {
    if(manager||_homeBusy||!active||_paused||_disposed)return;
    final n=generation,id=project['id'];
    if(id==null)return;
    _homeBusy=true;
    try{
      final now=today;
      final result=await read(start:month(now,-11),end:now,projectId:id);
      if(n!=generation||id!=project['id']||_disposed||_paused)return;
      homeData=result;_tell();
      
    }catch(_){}finally{_homeBusy=false;}
  }
  Future<void> _months() async {
    if(!manager||!active||project['id']==null)return;
    final id=project['id'],v=data['version'];
    if(_monthProject==id&&_monthVersion==v)return;
    if(_monthProject!=id)availableMonths.clear();
    _monthProject=id;_monthVersion=v;
    // Probe actual historical months. Never offer a month without a recorded movement.
    final first=project['book']??project['start']??today;
    final earliest=month(first is String?first:today);
    final now=today,n=generation;
    try{
      for(var d=month(now,-1); d.compareTo(earliest)>=0;d=month(d,-1)){
        if(n!=generation||project['id']!=id||_monthVersion!=v||_disposed)return;
        final r=await read(start:d,end:shift(month(d,1),-1),projectId:id);
        if(n!=generation||project['id']!=id||_monthVersion!=v||_disposed)return;
        if(rows(r['recent']).isNotEmpty||rows(r['workers']).any((w)=>(w['count']??0)>0)||(r['contract']?['count']??0)>0){availableMonths.add(d);_tell();}
        else if(availableMonths.remove(d))_tell();
      }
    }catch(_){if(_monthVersion==v)_monthVersion=null;}
  }
  final bool manager;
  final Transport api;
  final navKey = Object();
  RowData auth = {}, data = {};
  RowData get project => data['project'] ?? <String, dynamic>{};
  List<RowData> get workers => rows(data['workers']);
  String get today => data['today'] ?? baghdad;
  String get from => data['from'] ?? today;
  String get to => data['to'] ?? today;
  bool get active => auth.isNotEmpty;
  String updated = '';
  bool hidden = false, offline = false, locked = false;
  int generation = 0, reads = 0;
  Timer? timer, heartbeat;
  WebSocket? channel;
  bool connecting = false;
  Future<void> subscribe() async {
    if (demo || connecting || channel != null || !active || _paused || _disposed) return;
    final epoch = generation;
    connecting = true;
    try {
      final uri = Uri.parse(url).replace(
        scheme: 'wss',
        path: '/realtime/v1/websocket',
        queryParameters: {'apikey': publish, 'vsn': '1.0.0'},
      );
      final socket = await WebSocket.connect(uri.toString());
      if (epoch != generation || !active || _paused || _disposed) {
        await socket.close();
        return;
      }
      channel = socket;
      int ref = 0;
      void send(String topic, String event, RowData payload) => socket.add(
        jsonEncode({
          'topic': topic,
          'event': event,
          'payload': payload,
          'ref': '${++ref}',
        }),
      );
      void stop() {
        if (channel == socket) {
          heartbeat?.cancel();
          channel = null;
        }
        unawaited(socket.close().then<void>((_) {}, onError: (_) {}));
      }

      socket.listen(
        (raw) {
          if (epoch != generation || locked || _paused || _disposed) return;
          try {
            final msg = jsonDecode(raw);
            if (msg['event'] == 'postgres_changes') {unawaited(retry());unawaited(refreshCommunication());}
            if (msg['event'] == 'phx_error' ||
                msg['event'] == 'phx_close' ||
                msg['payload']?['status'] == 'error')
              stop();
          } catch (_) {
            stop();
          }
        },
        onError: (_) => stop(),
        onDone: stop,
        cancelOnError: true,
      );
      send('realtime:sijil', 'phx_join', {
        'config': {
          'broadcast': {'ack': false, 'self': false},
          'presence': {'key': ''},
          'postgres_changes': [
            {'event': '*', 'schema': 'public', 'table': 'sijil_changes'},
          ],
        },
        'access_token': auth['token'],
      });
      heartbeat = Timer.periodic(const Duration(seconds: 25), (_) {
        try {
          if (socket.readyState == WebSocket.open && !_paused)
            send('phoenix', 'heartbeat', {});
        } catch (_) { stop(); }
      });
    } catch (_) {
      /* Polling remains available if the channel is unavailable. */
    } finally {
      connecting = false;
    }
  }

  Future<RowData> call(RowData q) async {
    final n = generation;
    try {
      var r = await api.send({...auth, ...q});
      if(n==generation && active && r['error']?.toString().startsWith('انتهت الجلسة')==true && await _renew()){r=await api.send({...auth,...q});}
      if (n != generation) throw 'انتهت الجلسة';
      if (r['error'] != null) {
        if (r['error'].toString().startsWith('انتهت الجلسة')) clear();
        throw r['error'];
      }
      return r;
    } catch (e) {
      if (n == generation && active && e == disconnected) {
        offline = true;
        _tell();
      }
      rethrow;
    }
  }

  Future<bool> login(String name, String password, [String? next]) async {
    final r = await call({
      'role': manager ? 'manager' : 'worker',
      'action': next == null ? 'login' : 'activate',
      'remember': vault != null,
      'args': {'username': name, 'password': password, 'next': next},
    });
    return _finishLogin(r);
  }

  Future<void> loginInvite(String code) async {
    if (manager || active || !RegExp(r'^[a-f0-9]{48}$').hasMatch(code)) {
      throw 'رمز دخول العامل غير صالح';
    }
    final result = await call({
      'role': 'worker',
      'action': 'loginInvite',
      'remember': vault != null,
      'args': {'code': code},
    });
    if (result['token'] == null || result['username'] == null) throw disconnected;
    await _finishLogin(result);
  }

  Future<bool> _finishLogin(RowData r) async {
    if (r['activate'] == true) return false;
    refreshToken=r.remove('refreshToken') as String?;
    auth = r;
    try {
      await _persist();
      await refresh(start:baghdad,end:baghdad);
      await _persist();
      _restored=true;
    } catch (e) {
      if(e==disconnected){offline=true;restoring=true;_tell();}
      else clear();
      rethrow;
    }
    _start();
    if(!demo)unawaited(runtime.invokeMethod<void>('notificationsPermission').catchError((_){}));
    return true;
  }

  Future<RowData> read({
    String? start,
    String? end,
    String? projectId,
    int skip = 0,
  }) => call({
    'action': 'read',
    'project': projectId ?? project['id'],
    'from': start ?? from,
    'to': end ?? to,
    'skip': skip,
  });
  Future<void> refresh({String? start, String? end, String? projectId}) async {
    final serial = ++reads;
    _refreshInFlight++;
    try {
    final rollover = from == today && to == today && today != baghdad;
    final r = await read(
      start: start ?? (rollover ? baghdad : null),
      end: end ?? (rollover ? baghdad : null),
      projectId: projectId,
    );
    if (serial != reads || _disposed) return;
    final previousProject=project['id'];
    if(previousProject!=r['project']?['id']){homeData={};communication={};_commSerial++;periodChoice=0;availableMonths.clear();}
    data = r;
    if(previousProject!=project['id'] && vault!=null && auth.isNotEmpty && _restored) unawaited(_persist().catchError((_){}));
    if(!manager && homeData.isEmpty && r['to']==r['today'])homeData=r;
    if(!manager)unawaited(refreshHome());else if(r['availableMonths'] is List){
      availableMonths..clear()..addAll((r['availableMonths'] as List).cast<String>());
    }else if(!demo)unawaited(_months());
    updated = stamp(DateTime.now().toUtc().toIso8601String());
    offline = locked = false;
    _tell();
    unawaited(refreshCommunication());
    } finally { _refreshInFlight--; }
  }

  Future<void> retry() async {
    if (_disposed || _paused) return;
    if(restoring && data.isEmpty){await restore();return;}
    // A realtime burst or a timed poll must not replace a user-selected
    // period/project that is still loading, or flood the network.
    if (!active || _refreshInFlight > 0) return;
    try {
      await refresh();
    } catch (_) {}
  }

  Future<RowData> write(RowData q) async {
    if (offline) throw disconnected;
    final result = await call(q);
    if (q['action'] == 'changePassword') {
      clear();
      return result;
    }
    try {
      await refresh(projectId: result['project']);
    } catch (_) {
      offline = true;
      _tell();
    }
    return result;
  }

  RowData command(
    String op,
    RowData args,
    String date, {
    int? version,
    String? projectId,
  }) => {
    'action': op,
    'key': operationId(),
    'date': date,
    'project': projectId ?? project['id'],
    'version': version ?? data['version'],
    'args': args,
  };
  String cash(dynamic n, {bool unit = true}) => hidden
      ? '••••'
      : n == null
      ? 'بانتظار التسعير'
      : '${isolate(format(n, arabic: project['arabic'] == true))}${unit ? " ${project['currency']}" : ""}';
  void toggle() {
    hidden = !hidden;
    _tell();
  }

  void pause() {
    // Android owns the worker background watcher; don't run a second Dart
    // poller or keep the UI socket alive while the app is backgrounded.
    _paused=true;
    timer?.cancel();heartbeat?.cancel();
    final old=channel;channel=null;
    if(old!=null)unawaited(old.close().then<void>((_) {},onError:(_) {}));
  }
  void resume() {
    if(_disposed)return;
    _paused=false;
    if(restoring){unawaited(restore());return;}
    if(active){_start();unawaited(retry());unawaited(refreshCommunication());}
  }

  void clear() {
    timer?.cancel();
    heartbeat?.cancel();
    channel?.close();
    channel = null;
    generation++;
    reads++;
    auth = {};
    refreshToken=null;homeData={};communication={};_commSerial++;availableMonths.clear();_monthProject=null;_monthVersion=null;restoring=false;_restored=true;
    if(vault!=null)unawaited(vault!.wipe().catchError((_){}));
    data = {};
    hidden = offline = locked = false;
    _tell();
  }

  void logout() {
    unawaited(
      api
          .send({...auth, 'action': 'logout', if(refreshToken!=null) 'refreshToken':refreshToken})
          .catchError((_) => <String, dynamic>{}),
    );
    clear();
  }

  @override
  void dispose() {
    _disposed=true;generation++;reads++;
    timer?.cancel();
    heartbeat?.cancel();
    channel?.close();
    channel = null;
    super.dispose();
  }
}
