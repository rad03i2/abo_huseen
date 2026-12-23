import 'package:data/data.dart';
import 'package:domain/domain.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class InboxApi implements Transport {
  String username = 'test';
  @override
  Future<RowData> send(RowData q) async => {
    'username': username,
    'project': 'site',
    'notices': [
      {'seq': 4, 'read': false, 'title': 'test', 'body': 'sample'},
    ],
    'messages': [
      {'message': 'not for the bridge'},
    ],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('only current authenticated inbox snapshots reach Android', () async {
    final api = InboxApi();
    final s = Session(false, api: api)
      ..auth = {'username': 'test', 'token': 'sample'}
      ..data = {
        'project': {'id': 'site'},
      };
    addTearDown(s.dispose);
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(runtime, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(runtime, null));
    await s.refreshCommunication();
    if (demo) {
      expect(calls, isEmpty);
      return;
    }
    expect(calls.single.method, 'observeInbox');
    expect(
      (calls.single.arguments as Map).keys,
      unorderedEquals(['project', 'username', 'notices']),
    );
    await s.commAction('comm', args: {'beforeNotice': 4});
    api.username = 'different';
    await s.refreshCommunication();
    expect(calls, hasLength(1));
  });
}
