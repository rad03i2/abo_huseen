import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:design_system/design_system.dart' hide find;

const dot =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

class ChatFixture implements Transport {
  final calls = <RowData>[];
  Completer<void>? sendGate, videoGate;
  bool denyMic = false, peerFailed = false;
  bool manager = false, active = false, grant = false;
  bool demoMeeting = false, expired = false, rejectMute = false;
  int last = 7;
  int total = 2;
  RowData person(int i) => {
    'name': 'عامل $i',
    'key': 'p$i',
    'portraitKey': 'p$i',
    'manager': false,
    'lastSeq': last,
    'canStart': grant,
  };
  @override
  Future<RowData> send(RowData q) async {
    calls.add(q);
    if (q['action'] == 'chatSend') await sendGate?.future;
    if (q["action"] == "chatCall" && q["args"]["mode"] == "inspect")
      return expired ? {"ended": true} : {"live": true, "ring": true};
    if (q['action'] == 'chatCall' && q['args']['silence'] != null && rejectMute)
      throw 'لا صلاحية لكتم المشارك';
    if (q['action'] == 'chatCall')
      return {
        'meeting': 'live',
        'endpoint': 'device',
        'site': 'مجمع',
        'manager': true,
        'self': {
          'endpoint': 'device',
          'name': 'سالم',
          'host': true,
          'manager': true,
        },
        'peers': [
          {'endpoint': 'second', 'name': 'محمد', 'muted': false, 'photo': dot},
        ],
        'incoming': <RowData>[],
      };
    if (q['action'] == 'chatGrant') {
      grant = q['args']['enabled'];
      return {'ok': true};
    }
    if (q['action'] == 'chatMedia')
      return {'type': q['args']['seq'] == 7 ? 'voice' : 'photo', 'media': dot};
    return {
      'username': 'test',
      'tools': true,
      'project': 'p',
      'canStart': manager || grant,
      'callActive': active,
      if (demoMeeting) ...{
        'meeting': 'live',
        'typing': ['محمد'],
      },
      'memberCount': 12,
      'photos': {'p0': dot},
      'readers': [for (var i = 0; i < 10; i++) person(i)],
      if (manager) 'members': [person(0)],
      'unread': 0,
      'chatUnread': 1,
      'notices': <RowData>[],
      'messages': <RowData>[
        if (demoMeeting)
          {
            'seq': 10,
            'message': 'سالم بدأ مكالمة',
            'meeting': 'live',
            'manager': true,
            'name': 'سالم',
          },
        if (demoMeeting)
          {
            'seq': 9,
            'message': 'سالم بدأ مكالمة',
            'meeting': 'old',
            'manager': true,
            'name': 'سالم',
          },
        for (var i = 0; i < total; i++)
          {
            'seq': 7 - i,
            'name': 'المدير',
            'manager': true,
            'message': 'رسالة ${7 - i}',
            'portraitKey': 'host',
            'created': '2026-12-27T07:30:00Z',
            if (i == 0) ...{
              'mediaType': 'voice',
              'reactions': [
                {
                  'emoji': '👍',
                  'n': 1,
                  'people': [person(0)],
                },
              ],
            },
            if (i == 1) 'mediaType': 'photo',
          },
      ],
    };
  }
}

void main() {
  test('Lock delay includes sleep, clock rollback and instant mode', () {
    for (final seconds in [30, 60, 120, 300]) {
      final limit = Duration(seconds: seconds);
      final brief = limit - const Duration(milliseconds: 1);
      expect(shouldRelock(seconds, brief, brief), isFalse);
      expect(shouldRelock(seconds, limit, Duration.zero), isTrue);
      expect(shouldRelock(seconds, Duration.zero, limit), isTrue);
    }
    expect(shouldRelock(0, Duration.zero, Duration.zero), isTrue);
    expect(
      shouldRelock(30, const Duration(seconds: -1), Duration.zero),
      isTrue,
    );
  });
  if (demo) return;
  Future<Session> open(
    WidgetTester t,
    ChatFixture api,
    List<MethodCall> calls, {
    double width = 365,
    double scale = 1,
  }) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    t.view.physicalSize = Size(width, 770);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = Session(api.manager, api: api)
      ..auth = {'username': 'test'}
      ..data = {
        'today': '2026-12-28',
        'project': {'id': 'p', 'name': 'مجمع'},
      };
    addTearDown(s.dispose);
    final messenger = t.binding.defaultBinaryMessenger;
    var pos = 0;
    messenger.setMockMethodCallHandler(runtime, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'callPermission':
          if (api.denyMic) throw PlatformException(code: 'permission');
          return null;
        case 'videoPermission':
          await api.videoGate?.future;
          return null;
        case 'callSync':
          return {
            'packets': [],
            'connected': api.peerFailed ? 0 : 1,
            'failed': api.peerFailed ? 1 : 0,
          };
        case 'meters':
          return <String, double>{'device': .05};
        case 'voiceAmplitude':
          return 7200;
        case 'finishVoice':
          return call.arguments == true ? dot : null;
        case 'waveform':
          return {
            'duration': 800,
            'peaks': [.2, 1.0, .3, .1, .8],
          };
        case 'playVoice':
          return 800;
        case 'voicePosition':
          return pos += 100;
        default:
          return null;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(runtime, null));
    await t.pumpWidget(
      MaterialApp(
        theme: theme(),
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: child!,
          ),
        ),
        home: Scaffold(
          body: Builder(
            builder: (c) => button('افتح', () => openCommunication(c, s, true)),
          ),
        ),
      ),
    );
    await t.tap(find.text('افتح'));
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 240));
    await t.pumpAndSettle();
    return s;
  }

  for (final manager in [false, true]) {
    testWidgets(
      'Back opens chat, background keeps the call (manager=$manager)',
      (t) async {
        final calls = <MethodCall>[];
        final api = ChatFixture()
          ..manager = manager
          ..active = true
          ..demoMeeting = true;
        await open(t, api, calls);
        await t.tap(find.text('انضمام'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
        await t.pump();
        expect(calls.where((c) => c.method == 'callStart'), hasLength(1));
        await t.binding.handlePopRoute();
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
        expect(find.text('العودة للمكالمة'), findsOneWidget);
        final before = calls.where((c) => c.method == 'callSync').length;
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await t.pump(const Duration(seconds: 3));
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pump();
        expect(
          calls.where((c) => c.method == 'callSync').length,
          greaterThan(before),
        );
        expect(calls.where((c) => c.method == 'callEnd'), isEmpty);
        expect(api.calls.where((q) => q['args']?['mode'] == 'leave'), isEmpty);
        await t.tap(find.text('العودة للمكالمة'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
        expect(calls.where((c) => c.method == 'callStart'), hasLength(1));
        await t.pumpWidget(const SizedBox.shrink());
        expect(
          calls.where((c) => c.method == 'callEnd').single.arguments,
          'device',
        );
      },
    );
  }
  testWidgets(
    'Camera permission granted after going home cannot resume video',
    (t) async {
      final calls = <MethodCall>[];
      final api = ChatFixture()
        ..demoMeeting = true
        ..active = true
        ..videoGate = Completer<void>();
      await open(t, api, calls);
      await t.tap(find.text('انضمام'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.tap(find.byTooltip('تشغيل الكاميرا'));
      await t.pump();
      expect(calls.where((c) => c.method == 'videoPermission'), hasLength(1));
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        t.binding.handleAppLifecycleStateChanged(state);
      }
      api.videoGate!.complete();
      await t.pump(const Duration(milliseconds: 1300));
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(state);
      }
      await t.pump();
      expect(
        calls.where((c) => c.method == 'camera' || c.method == 'callEnd'),
        isEmpty,
      );
      await t.tap(find.byTooltip('تشغيل الكاميرا'));
      await t.pump();
      expect(calls.lastWhere((c) => c.method == 'camera').arguments, {
        'endpoint': 'device',
        'enabled': true,
      });
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('Declined microphone permission starts no endpoint', (t) async {
    final calls = <MethodCall>[];
    final api = ChatFixture()
      ..demoMeeting = true
      ..active = true
      ..denyMic = true;
    await open(t, api, calls);
    await t.tap(find.text('انضمام'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('اسمح بالميكروفون للمشاركة'), findsOneWidget);
    expect(
      calls.where((c) => c.method == 'callStart' || c.method == 'callEnd'),
      isEmpty,
    );
    expect(api.calls.where((q) => q['args']?['mode'] == 'join'), isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'Group stays open after one failed WebRTC peer and omits native portraits',
    (t) async {
      final calls = <MethodCall>[];
      final api = ChatFixture()
        ..demoMeeting = true
        ..active = true
        ..peerFailed = true;
      await open(t, api, calls);
      await t.tap(find.text('انضمام'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.pump(const Duration(milliseconds: 1400));
      expect(find.textContaining('تعذّر ربط 1'), findsOneWidget);
      expect(calls.where((c) => c.method == 'callSync').length, greaterThan(1));
      for (final c in calls.where(
        (c) => c.method == 'callStart' || c.method == 'callSync',
      )) {
        expect(c.arguments.toString(), isNot(contains(dot)));
      }
      expect(calls.where((c) => c.method == 'callEnd'), isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'A participant leaving while a mute request is pending does not hang up',
    (t) async {
      final calls = <MethodCall>[];
      final api = ChatFixture()
        ..active = true
        ..demoMeeting = true
        ..manager = true
        ..rejectMute = true;
      await open(t, api, calls);
      await t.tap(find.text('انضمام'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('كتم المشارك'));
      await t.pumpAndSettle();
      await t.tap(find.text('كتم الميكروفون').last);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 2));
      await t.pump(const Duration(seconds: 2));
      expect(
        api.calls.where((c) => c['args']?['silence'] != null),
        hasLength(1),
      );
      expect(calls.where((m) => m.method == 'callEnd'), isEmpty);
      expect(calls.where((m) => m.method == 'callSync').length, greaterThan(1));
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('Ended invitations never request microphone', (t) async {
    final calls = <MethodCall>[];
    final api = ChatFixture()
      ..active = true
      ..demoMeeting = true
      ..expired = true;
    await open(t, api, calls);
    await t.tap(find.text('انضمام'));
    await t.pumpAndSettle();
    expect(
      calls.where(
        (c) => {'callPermission', 'callStart', 'callEnd'}.contains(c.method),
      ),
      isEmpty,
    );
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Hold, slide to cancel or lock, review without sending', (
    t,
  ) async {
    final api = ChatFixture();
    final calls = <MethodCall>[];
    await open(t, api, calls);
    for (final lock in [false, true]) {
      final finger = await t.startGesture(
        t.getCenter(find.byTooltip('تسجيل صوتي')),
      );
      await t.pump(const Duration(milliseconds: 630));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byTooltip('إنهاء التسجيل'), findsOneWidget);
      await finger.moveBy(lock ? const Offset(0, -90) : const Offset(90, 0));
      await finger.up();
      await t.pump();
      if (lock) {
        expect(find.byTooltip('إنهاء التسجيل'), findsOneWidget);
        await t.tap(find.byTooltip('إنهاء التسجيل'));
      }
      await t.pumpAndSettle();
      expect(calls.lastWhere((m) => m.method == 'finishVoice').arguments, lock);
    }
    expect(api.calls.where((q) => q['action'] == 'chatSend'), isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('New draft survives delayed acknowledgement', (t) async {
    final api = ChatFixture()..sendGate = Completer<void>();
    final s = await open(t, api, []);
    await t.enterText(find.byType(TextField), 'الأولى');
    await t.pump();
    await t.tap(find.byTooltip('إرسال الرسالة'));
    await t.pump();
    await t.enterText(find.byType(TextField), 'الثانية');
    api.sendGate!.complete();
    await t.pumpAndSettle();
    expect(find.text('الثانية'), findsOneWidget);
    expect(s.roomDraft('p:false')?['text'], 'الثانية');
    expect(api.calls.where((q) => q['action'] == 'chatSend'), hasLength(1));
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Arabic room layout and repeated opening and teardown', (
    t,
  ) async {
    for (var i = 0; i < 30; i++) {
      final w = [320, 360, 390, 430, 600, 800][i % 6].toDouble();
      await open(
        t,
        ChatFixture()..manager = true,
        [],
        width: w,
        scale: [1.0, 1.5, 2.0][i ~/ 6 % 3],
      );
      expect(t.takeException(), isNull, reason: 'width $w cycle $i');
      await t.pumpWidget(const SizedBox.shrink());
    }
  });
  testWidgets('Read markers, inline media and reaction details for workers', (
    t,
  ) async {
    final api = ChatFixture(), calls = <MethodCall>[];
    final s = await open(t, api, calls);
    expect(find.byTooltip('مكالمة صوتية جماعية'), findsNothing);
    expect(find.text('عرض الصورة'), findsNothing);
    expect(find.bySemanticsLabel('صورة الرسالة'), findsOneWidget);
    expect(find.text('+1'), findsOneWidget);
    expect(
      api.calls.any(
        (c) => c['action'] == 'chatRead' && c['args']['through'] == 7,
      ),
      isTrue,
    );
    await t.tap(find.text('+1'));
    await t.pumpAndSettle();
    expect(find.text('شاهد الرسالة • 10'), findsOneWidget);
    await t.pageBackIfPossible();
    await t.tap(find.text('👍 1'));
    await t.pumpAndSettle();
    expect(find.text('عامل 0'), findsOneWidget);
    await t.pageBackIfPossible();
    await t.longPress(find.text('رسالة 7'));
    await t.pumpAndSettle();
    expect(
      calls.where((c) => c.method == 'sound' && c.arguments == 'reaction'),
      isEmpty,
    );
    await t.tap(find.byTooltip('❤️'));
    await t.pumpAndSettle();
    expect(
      calls.where((c) => c.method == 'sound' && c.arguments == 'reaction'),
      hasLength(1),
    );
    await t.tap(find.byTooltip('تشغيل الرسالة الصوتية'));
    await t.pump();
    expect(find.byTooltip('إيقاف'), findsOneWidget);
    for (var i = 0; i < 10; i++)
      await t.pump(const Duration(milliseconds: 100));
    expect(find.byTooltip('تشغيل الرسالة الصوتية'), findsOneWidget);
    api.active = true;
    api.last = 6;
    await s.refreshCommunication();
    await t.pumpAndSettle();
    expect(find.byTooltip('انضمام إلى المكالمة'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('chat-6')),
        matching: find.text('+1'),
      ),
      findsOneWidget,
    );
    expect(api.calls.where((c) => c['action'] == 'chatMedia'), hasLength(2));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('A live invitation joins that meeting with the camera off', (
    t,
  ) async {
    final api = ChatFixture()
      ..manager = true
      ..active = true
      ..demoMeeting = true;
    final calls = <MethodCall>[];
    await open(t, api, calls);
    expect(find.textContaining('محمد يكتب'), findsOneWidget);
    expect(find.text('انضمام'), findsOneWidget);
    expect(find.text('انتهت المكالمة'), findsOneWidget);
    await t.tap(find.text('انضمام'));
    await t.pumpAndSettle();
    expect(
      api.calls.firstWhere((q) => q['action'] == 'chatCall')['args']['meeting'],
      'live',
    );
    expect(find.textContaining('سالم • أنت'), findsOneWidget);
    expect(find.text('محمد'), findsOneWidget);
    expect(
      calls.any((c) => c.method == 'camera' || c.method == 'videoPermission'),
      false,
    );
    expect(find.byTooltip('تشغيل الكاميرا'), findsOneWidget);
    expect(find.byTooltip('كتم المشارك'), findsOneWidget);
    expect(find.byTooltip('التحويل إلى سماعة الأذن'), findsOneWidget);
    await t.tap(find.byTooltip('التحويل إلى سماعة الأذن'));
    await t.pump();
    expect(
      calls.lastWhere((c) => c.method == 'callControl').arguments['speaker'],
      false,
    );
    await t.tap(find.byTooltip('إنهاء للجميع'));
    await t.pumpAndSettle();
    expect(find.text('إنهاء المكالمة للجميع؟'), findsOneWidget);
    await t.tap(find.text('إنهاء'));
    await t.pumpAndSettle();
    expect(
      api.calls.any(
        (q) => q['action'] == 'chatCall' && q['args']['mode'] == 'leave',
      ),
      true,
    );
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Manager controls a worker call grant', (t) async {
    final api = ChatFixture()..manager = true;
    await open(t, api, []);
    await t.tap(find.byTooltip('الأعضاء'));
    await t.pumpAndSettle();
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    expect(api.grant, isTrue);
    expect(
      api.calls.singleWhere(
        (c) => c['action'] == 'chatGrant',
      )['args']['member'],
      'p0',
    );
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Profile bytes remain stable between refreshes', (t) async {
    final a = (profilePhoto(dot, 40) as ClipOval).child as Image;
    final b = (profilePhoto(dot, 40) as ClipOval).child as Image;
    expect(a.image, equals(b.image));
    expect(a.gaplessPlayback, isTrue);
    expect(base64Decode(dot), isNotEmpty);
  });
}

extension on WidgetTester {
  Future<void> pageBackIfPossible() async {
    await binding.handlePopRoute();
    await pumpAndSettle();
  }
}
