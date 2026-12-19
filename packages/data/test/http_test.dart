import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:domain/domain.dart';
import 'package:data/data.dart';

class LoseReply implements Transport {
  final api = Api();
  bool drop = true;
  @override
  Future<RowData> send(RowData q) async {
    final r = await api.send(q);
    if (q['action'] == 'postWorkerPayment' && drop) {
      drop = false;
      throw disconnected;
    }
    return r;
  }
}

void main() {
  test('Arabic input and historical estimates', () {
    expect(number('١٢٥٬٧٥٠٬٠٠٠'), 125750000);
    expect(format(125750000), '125,750,000');
    expect(saturday('2026-12-25'), '2026-12-19');
    expect(
      estimate({'day': 40000, 'standard': 480, 'extra': 6000}, 360, 120),
      42000,
    );
  });
  test(
    'HTTP two isolated applications, transient failure, lost reply, restart',
    () async {
      final server = await Process.start('node', [
        '../../tools/demo_server/main.mjs',
      ]);
      addTearDown(() {
        server.kill();
      });
      await server.stdout.first.timeout(const Duration(seconds: 10));
      final m = Session(true, api: LoseReply()), w = Session(false);
      addTearDown(m.dispose);
      addTearDown(w.dispose);
      expect(await m.login('manager.test', 'Demo-Mgr-481!'), true);
      expect(await w.login('maher.test', 'Demo-Worker-482!'), true);
      final id = w.workers.single['id'];
      final batch = m.command('saveAttendanceBatch', {
        'rows': [
          {'worker': id, 'state': 'كامل', 'internal': 'خاص'},
        ],
      }, m.today);
      final preview = await m.call({
        ...batch,
        'action': 'preview',
        'command': batch['action'],
      });
      expect(preview['days'].first['amount'], 40000);
      await w.refresh();
      expect(w.workers.single['balance'], 0);
      await m.write(batch);
      final pay = m.command('postWorkerPayment', {
        'worker': id,
        'amount': 10000,
        'type': 'أجر',
      }, m.today);
      await expectLater(m.write(pay), throwsA(disconnected));
      expect(m.offline, true);
      await m.retry();
      await m.write(pay);
      await w.refresh();
      expect(w.workers.single['balance'], 30000);
      expect(w.workers.single['day'].containsKey('internal'), false);
      expect(w.data['contract'], isNull);
      server.kill();
      await server.exitCode;
      await w.retry();
      expect(w.offline, true);
      expect(w.workers.single['balance'], 30000);
      w.clear();
      expect(w.workers, isEmpty);
      expect(w.auth, isEmpty);
      final fresh = Session(false);
      expect(fresh.active, false);
      fresh.dispose();
    },
  );
}
