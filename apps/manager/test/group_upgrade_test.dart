import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:design_system/design_system.dart' hide find;

const dot =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

class ChatFixture implements Transport {
  final calls = <RowData>[];
  bool manager = false, active = false, grant = false;
  bool demoMeeting = false;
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
          {'endpoint': 'second', 'name': 'محمد', 'muted': false},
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
  if (demo) return;
  Future<Session> open(
    WidgetTester t,
    ChatFixture api,
    List<MethodCall> calls,
  ) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    t.view.physicalSize = const Size(365, 770);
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
        case 'callSync':
          return {'packets': [], 'connected': 1};
        case 'meters':
          return <String, double>{'device': .05};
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
      hasLength(1),
    );
    await t.pageBackIfPossible();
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
    await t.tap(find.byTooltip('إنهاء للجميع'));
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
