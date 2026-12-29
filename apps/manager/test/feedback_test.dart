import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:design_system/design_system.dart' hide find;

void main() {
  test('worker portraits use unique sequential codes and remain stable', () {
    final indices = <int>{};
    for (int n = 1001; n < 1009; n++) {
      final row = {'id': 'worker-$n', 'code': 'W$n', 'name': 'first'};
      indices.add(workerPortraitIndex(row));
      expect(
        workerPortraitIndex(row),
        workerPortraitIndex({...row, 'name': 'renamed'}),
      );
    }
    expect(indices.length, 8);
    expect(icons, [
      'rebar_footing',
      'rebar_column',
      'rebar_slab',
      'rebar_column',
      'rebar_slab',
    ]);
  });

  testWidgets(
    'click sound only for accepted controls and not back, drag or blank',
    (t) async {
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(runtime, (c) async {
        if (c.method == 'sound') calls.add(c.arguments as String);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(runtime, null));
      final s = Session(true);
      // No network or vault is needed to render the shared UI.
      s.auth = {'token': 'test'};
      s.data = {
        'project': {'id': 'p'},
      };
      int actions = 0;
      await t.pumpWidget(
        Sijil(
          s,
          (c) => Scaffold(
            body: SafeArea(
              child: Column(
                children: [
                  button('زر', () => actions++),
                  button('معطّل', null),
                  choices(['واحد', 'اثنان'], 0, (_) => actions++),
                  tile(
                    'صف',
                    () => page(
                      c,
                      'صفحة',
                      (x, set) => [const SizedBox(height: 80)],
                    ),
                  ),
                  const Expanded(
                    child: ColoredBox(
                      color: Colors.white,
                      child: SizedBox.expand(key: ValueKey('blank')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('blank')));
      await t.tap(find.text('معطّل'));
      await t.drag(find.byKey(const ValueKey('blank')), const Offset(0, -100));
      await t.pumpAndSettle();
      expect(calls, isEmpty);
      await t.tap(find.text('زر'));
      await t.pumpAndSettle();
      expect(actions, 1);
      expect(calls, ['touch']);
      await t.tap(find.text('اثنان'));
      await t.pumpAndSettle();
      expect(actions, 2);
      expect(calls, ['touch', 'touch']);
      await t.tap(find.text('صف'));
      await t.pumpAndSettle();
      expect(calls, ['touch', 'touch', 'touch']);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(calls, ['touch', 'touch', 'touch']);
      await t.pumpWidget(const SizedBox());
    },
  );
}
