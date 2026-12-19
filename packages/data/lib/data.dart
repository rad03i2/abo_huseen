import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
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

class Session extends ChangeNotifier {
  Session(this.manager, {Transport? api}) : api = api ?? Api();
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
    if (demo || connecting || channel != null || !active) return;
    final epoch = generation;
    connecting = true;
    try {
      final uri = Uri.parse(url).replace(
        scheme: 'wss',
        path: '/realtime/v1/websocket',
        queryParameters: {'apikey': publish, 'vsn': '1.0.0'},
      );
      final socket = await WebSocket.connect(uri.toString());
      if (epoch != generation || !active) {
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
        unawaited(socket.close());
      }

      socket.listen(
        (raw) {
          if (epoch != generation || locked) return;
          try {
            final msg = jsonDecode(raw);
            if (msg['event'] == 'postgres_changes') retry();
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
        if (socket.readyState == WebSocket.open)
          send('phoenix', 'heartbeat', {});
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
      final r = await api.send({...auth, ...q});
      if (n != generation) throw 'انتهت الجلسة';
      if (r['error'] != null) {
        if (r['error'].startsWith('انتهت الجلسة')) clear();
        throw r['error'];
      }
      return r;
    } catch (e) {
      if (n == generation && active && e == disconnected) {
        offline = true;
        notifyListeners();
      }
      rethrow;
    }
  }

  Future<bool> login(String name, String password, [String? next]) async {
    final r = await call({
      'role': manager ? 'manager' : 'worker',
      'action': next == null ? 'login' : 'activate',
      'args': {'username': name, 'password': password, 'next': next},
    });
    if (r['activate'] == true) return false;
    auth = r;
    try {
      await refresh();
    } catch (_) {
      clear();
      rethrow;
    }
    unawaited(subscribe());
    timer = Timer.periodic(const Duration(seconds: 15), (_) async {
      if (locked) return;
      unawaited(subscribe());
      try {
        final x = await call({'action': 'version'});
        if (offline || x['version'] != data['version'] || today != baghdad)
          await refresh();
      } catch (_) {}
    });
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
    final rollover = from == today && to == today && today != baghdad;
    final r = await read(
      start: start ?? (rollover ? baghdad : null),
      end: end ?? (rollover ? baghdad : null),
      projectId: projectId,
    );
    if (serial != reads) return;
    data = r;
    updated = stamp(DateTime.now().toUtc().toIso8601String());
    offline = locked = false;
    notifyListeners();
  }

  Future<void> retry() async {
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
      notifyListeners();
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
    notifyListeners();
  }

  void pause() {
    if (active) {
      locked = true;
      notifyListeners();
    }
  }

  void clear() {
    timer?.cancel();
    heartbeat?.cancel();
    channel?.close();
    channel = null;
    generation++;
    reads++;
    auth = {};
    data = {};
    hidden = offline = locked = false;
    notifyListeners();
  }

  void logout() {
    unawaited(
      api
          .send({...auth, 'action': 'logout'})
          .catchError((_) => <String, dynamic>{}),
    );
    clear();
  }

  @override
  void dispose() {
    timer?.cancel();
    heartbeat?.cancel();
    channel?.close();
    channel = null;
    super.dispose();
  }
}
