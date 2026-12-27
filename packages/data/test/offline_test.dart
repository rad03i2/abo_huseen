import 'dart:async';
import 'dart:convert';
import 'package:data/data.dart';
import 'package:domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

class Box implements SessionVault {
  String? contents;
  bool fail = false;
  @override
  Future<RowData?> load() async =>
      contents == null ? null : jsonDecode(contents!);
  @override
  Future<void> save(RowData v) async {
    if (fail) throw 'full';
    contents = jsonEncode(v);
  }

  @override
  Future<void> wipe() async {
    contents = null;
  }
}

class Server implements Transport {
  int version = 7;
  String who = 'test';
  bool down = false, lost = false, disabled = false;
  Completer<void>? wait;
  final operations = <String, RowData>{};
  final sent = <String>[];
  @override
  Future<RowData> send(RowData q) async {
    if (wait != null) await wait!.future;
    if (down) throw disconnected;
    if (disabled) return {'error': 'انتهت الجلسة، سجّل الدخول مجدداً'};
    if (q['action'] == 'login')
      return {
        'username': who,
        'token': 'secret-token',
        'refreshToken': 'test-only-secret',
      };
    if (q['key'] != null) {
      sent.add(q['key']);
      if (operations.containsKey(q['key'])) return operations[q['key']]!;
      if (q['version'] != version)
        return {
          'error': 'تغيّرت البيانات من جهاز آخر، حدّث وراجع النسخة الجديدة',
        };
      final result = operations[q['key']] = {'version': ++version};
      if (lost) {
        lost = false;
        throw disconnected;
      }
      return result;
    }
    return {
      'username': who,
      'version': version,
      'today': baghdad,
      'from': q['from'] ?? baghdad,
      'to': q['to'] ?? baghdad,
      'project': {'id': 'one', 'currency': 'د.ع'},
      'projects': [
        {'id': 'one'},
      ],
      'workers': [
        {'id': 'a', 'name': 'اختبار', 'history': [], 'balance': 1000},
      ],
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final manager in [true, false]) {
    test(
      'local launch does not wait for a network roundtrip, isolated cache $manager',
      () async {
        final credentials = Box(), cache = Box(), api = Server();
        Session session() =>
            Session(manager, vault: credentials, local: cache, api: api);
        final a = session();
        await a.login('test', 'never-persist');
        a.dispose();
        expect(cache.contents, isNot(contains('secret-token')));
        expect(cache.contents, isNot(contains('never-persist')));
        api.wait = Completer<void>();
        final b = session();
        await b.restore().timeout(const Duration(seconds: 1));
        expect(b.workers.single['name'], 'اختبار');
        expect(b.restoring, false);
        api.wait!.complete();
        await Future<void>.delayed(Duration.zero);
        b.dispose();
        credentials.contents = credentials.contents!.replaceAll(
          '"test"',
          '"other"',
        );
        api.down = true;
        final other = session();
        await other.restore();
        expect(other.workers, isEmpty);
        other.dispose();
      },
    );
  }
  test(
    'offline ledger and attendance are durable and ordered, rollback lost response safely',
    () async {
      final credentials = Box(), cache = Box(), api = Server();
      Session session() =>
          Session(true, vault: credentials, local: cache, api: api);
      final a = session();
      await a.login('test', 'test');
      api.down = true;
      final q = a.command('postWorkerPayment', {
        'amount': 100,
        'worker': 'a',
      }, a.today);
      expect((await a.write(q))['queued'], true);
      await a.write(q);
      final day = a.command('saveAttendanceBatch', {
        'rows': [
          {'worker': 'a', 'state': 'كامل'},
        ],
      }, a.today);
      await a.write(day);
      expect(a.pendingWork.length, 2);
      expect(a.savedDay('a', a.today)?['state'], 'كامل');
      expect((await a.read(start: a.today, end: a.today))['version'], 7);
      await expectLater(
        a.write(
          a.command('newSupervisor', {'password': 'never-persist'}, a.today),
        ),
        throwsA(anything),
      );
      expect(cache.contents, isNot(contains('never-persist')));
      a.dispose();
      final b = session();
      await b.restore();
      await Future<void>.delayed(Duration.zero);
      expect(b.pendingWork.length, 2);
      api.down = false;
      api.lost = true;
      await b.retry();
      expect(api.operations.length, 1);
      await b.retry();
      expect(api.operations.length, 2);
      expect(api.sent[0], api.sent[1]);
      expect(b.pendingWork, isEmpty);
      expect(api.version, 9);
      b.dispose();
    },
  );
  test(
    'remote conflicts require review and failed local persistence never reports success',
    () async {
      final api = Server(),
          cache = Box(),
          s = Session(true, vault: Box(), local: cache, api: api);
      await s.login('test', 'test');
      api.down = true;
      cache.fail = true;
      final q = s.command('postWorkerPayment', {
        'amount': 10,
        'worker': 'a',
      }, s.today);
      await expectLater(s.write(q), throwsA(anything));
      expect(s.pendingWork, isEmpty);
      cache.fail = false;
      await s.write(q);
      api.version++;
      api.down = false;
      await s.retry();
      expect(s.syncProblem, isNotEmpty);
      expect(api.operations, isEmpty);
      await s.retry();
      expect(api.operations, isEmpty);
      expect(s.pendingWork.length, 1);
      await s.resolvePending(resubmit: true);
      expect(api.operations.length, 1);
      expect(s.pendingWork, isEmpty);
      s.dispose();
    },
  );
  test(
    'worker request syncs once on reconnect and disabled accounts lose the local view',
    () async {
      final api = Server(), vault = Box(), cache = Box();
      Session open() => Session(false, api: api, vault: vault, local: cache);
      final s = open();
      await s.login('test', 'secret');
      api.down = true;
      await s.write(s.command('requestAdvance', {'amount': 100}, s.today));
      s.dispose();
      final restored = open();
      await restored.restore();
      await Future<void>.delayed(Duration.zero);
      expect(restored.pendingWork.single['action'], 'requestAdvance');
      api.down = false;
      await restored.retry();
      expect(api.operations.length, 1);
      expect(restored.pendingWork, isEmpty);
      api.disabled = true;
      await restored.retry();
      expect(restored.active, isFalse);
      expect(restored.data, isEmpty);
      expect(vault.contents, isNull);
      expect(cache.contents, isNull);
      restored.dispose();
    },
  );
}
