import 'dart:async';
import 'package:data/data.dart';
import 'package:domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

class DelayedRead implements Transport {
  final requests = <RowData>[];
  final result = Completer<RowData>();
  @override
  Future<RowData> send(RowData q) {
    requests.add(q);
    return result.future;
  }
}

void main() {
  test(
    'automatic refresh does not override an in-flight selected period',
    () async {
      final api = DelayedRead();
      final session = Session(true, api: api)
        ..auth = {'token': 'test'}
        ..data = {
          'project': {'id': 'p'},
          'today': '2026-12-20',
          'from': '2026-12-20',
          'to': '2026-12-20',
          'version': 1,
        };
      addTearDown(session.dispose);
      final selected = session.refresh(start: '2026-11-01', end: '2026-11-30');
      await Future.wait([session.retry(), session.retry(), session.retry()]);
      expect(api.requests.length, 1);
      expect(api.requests.single['from'], '2026-11-01');
      api.result.complete({
        'project': {'id': 'p'},
        'today': '2026-12-20',
        'from': '2026-11-01',
        'to': '2026-11-30',
        'version': 2,
        'availableMonths': ['2026-11-01'],
      });
      await selected;
      expect(session.from, '2026-11-01');
      expect(session.to, '2026-11-30');
      expect(session.offline, isFalse);
    },
  );
}
