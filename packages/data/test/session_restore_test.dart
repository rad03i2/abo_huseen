import 'package:data/data.dart';
import 'package:domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryVault implements SessionVault {
  RowData? value;
  @override
  Future<RowData?> load() async => value;
  @override
  Future<void> save(RowData data) async {
    value = Map.of(data);
  }

  @override
  Future<void> wipe() async {
    value = null;
  }
}

class FakeTransport implements Transport {
  bool expired = false, down = false;
  int logins = 0, renewals = 0;
  @override
  Future<RowData> send(RowData q) async {
    if (down) throw disconnected;
    if (q['action'] == 'login') {
      logins++;
      expired = false;
      return {
        'token': 'token$logins',
        'username': 'manager.test',
        'refreshToken': 'refresh$logins',
      };
    }
    if (q['action'] == 'renew') {
      renewals++;
      expired = false;
      return {
        'token': 'new$renewals',
        'username': 'manager.test',
        'refreshToken': 'newRefresh$renewals',
      };
    }
    if (q['action'] == 'logout') return {};
    if (expired) return {'error': 'انتهت الجلسة، سجّل الدخول مجدداً'};
    return {
      'version': 1,
      'today': baghdad,
      'from': baghdad,
      'to': baghdad,
      'project': {'id': 'project', 'currency': 'د.ع'},
      'workers': [],
      'projects': [],
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'encrypted-vault contract: restore without password prompt, renew on expiry, clear on logout',
    () async {
      final v = MemoryVault(), api = FakeTransport();
      final a = Session(true, api: api, vault: v);
      expect(await a.login('manager.test', 'password1234'), true);
      expect(v.value?['project'], 'project');
      expect(v.value?['refreshToken'], 'refresh1');
      expect(v.value.toString(), isNot(contains('password1234')));
      a.dispose();
      final b = Session(true, api: api, vault: v);
      await b.restore();
      expect(b.active, true);
      expect(api.logins, 1);
      api.expired = true;
      await b.refresh();
      expect(b.active, true);
      expect(api.logins, 1);
      expect(api.renewals, 1);
      b.logout();
      await Future<void>.delayed(Duration.zero);
      expect(v.value, isNull);
      expect(b.active, false);
      b.dispose();
    },
  );
  test(
    'temporary network failure retains stored session and allows retry',
    () async {
      final v = MemoryVault(), api = FakeTransport();
      final a = Session(true, api: api, vault: v);
      await a.login('manager.test', 'password1234');
      a.dispose();
      api.down = true;
      final b = Session(true, api: api, vault: v);
      await b.restore();
      expect(b.restoring, true);
      expect(v.value, isNotNull);
      api.down = false;
      await b.restore();
      expect(b.active, true);
      expect(b.restoring, false);
      b.dispose();
    },
  );
}
