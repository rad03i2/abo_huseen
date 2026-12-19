import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:data/data.dart';
import 'package:domain/domain.dart';
export 'package:fluentui_system_icons/fluentui_system_icons.dart';
export 'package:data/data.dart';
export 'package:domain/domain.dart';
part 'forms.dart';
part 'statement.dart';
part 'login.dart';

const bg = Color(0xfffafafb),
    ink = Color(0xff151619),
    muted = Color(0xff555c65),
    line = Color(0xffe8eaed),
    soft = Color(0xfff0f1f3),
    teal = Color(0xff006d73),
    green = Color(0xff126744),
    amber = Color(0xff924c09),
    red = Color(0xffb4232c),
    edge = Color(0xff81858b);
const icons = [
  'brick',
  'classical_building',
  'house',
  'classical_building',
  'house',
];
const gap = SizedBox(height: 16), small = SizedBox(height: 8);
BorderRadius radius(double n) => BorderRadius.circular(n);
TextStyle font([
  double size = 15,
  FontWeight weight = FontWeight.w500,
  Color color = ink,
]) => TextStyle(
  fontSize: size,
  fontWeight: weight,
  color: color,
  height: 1.48,
  letterSpacing: 0,
  fontFeatures: const [FontFeature.tabularFigures()],
);
Widget title(String s) => Text(s, style: font(25, FontWeight.w700));
Widget sub(String s, [Color color = muted]) =>
    Text(s, style: font(14, FontWeight.w400, color));
Widget strong(String s) => Text(s, style: font(17, FontWeight.w600));
Widget art(String name, [double size = 44]) => Image.asset(
  'assets/icons/$name.png',
  package: 'design_system',
  width: size,
  height: size,
  cacheWidth: (size * 3).round(),
  excludeFromSemantics: true,
);
Widget badge(String s, [Color color = teal]) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
  decoration: BoxDecoration(
    color: color.withValues(alpha: .075),
    borderRadius: radius(16),
  ),
  child: Text(s, style: font(13, FontWeight.w600, color)),
);
Widget pair(Widget a, Widget b) => LayoutBuilder(
  builder: (c, box) =>
      box.maxWidth < 258 || MediaQuery.textScalerOf(c).scale(15) > 21
      ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [a, b])
      : Row(
          children: [
            Expanded(child: a),
            const SizedBox(width: 8),
            Flexible(
              flex: 1,
              child: Align(alignment: AlignmentDirectional.centerEnd, child: b),
            ),
          ],
        ),
);
Widget section(String name, {String? image, Widget? action}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 8),
  child: Row(
    children: [
      if (image != null) ...[art(image, 36), const SizedBox(width: 10)],
      Expanded(child: strong(name)),
      if (action != null)
        Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: action,
          ),
        ),
    ],
  ),
);
Widget panel(List<Widget> contents, {bool main = false}) => Container(
  width: double.infinity,
  decoration: BoxDecoration(
    color: Colors.white,
    border: Border.all(color: line),
    borderRadius: radius(24),
    boxShadow: main
        ? [
            const BoxShadow(
              color: Color(0x0a000000),
              offset: Offset(0, 4),
              blurRadius: 16,
            ),
          ]
        : null,
  ),
  padding: const EdgeInsets.all(18),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: contents,
  ),
);
Widget button(String name, VoidCallback? run, {bool outline = false}) => outline
    ? OutlinedButton(
        onPressed: run,
        child: Text(name, textAlign: TextAlign.center),
      )
    : FilledButton(
        onPressed: run,
        child: Text(name, textAlign: TextAlign.center),
      );
Widget link(String s, VoidCallback run) =>
    TextButton(onPressed: run, child: Text(s));
Widget iconButton(String s, IconData icon, VoidCallback run) =>
    IconButton(tooltip: s, onPressed: run, icon: Icon(icon));
Widget tile(
  String name,
  VoidCallback run, {
  String? image,
  String? detail,
  Widget? end,
}) => InkWell(
  onTap: run,
  borderRadius: radius(16),
  child: Container(
    constraints: const BoxConstraints(minHeight: 58),
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        if (image != null) ...[art(image, 35), const SizedBox(width: 12)],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: font(16, FontWeight.w600)),
              if (detail != null) sub(detail),
            ],
          ),
        ),
        if (end != null)
          Flexible(child: end)
        else
          const Icon(
            FluentIcons.chevron_left_24_regular,
            color: muted,
            size: 18,
          ),
      ],
    ),
  ),
);
Widget empty(String s) => Padding(
  padding: const EdgeInsets.all(22),
  child: Column(children: [art('open_file_folder', 68), small, sub(s)]),
);
Widget choices(List<String> names, int current, ValueChanged<int> change) =>
    Wrap(
      spacing: 4,
      children: [
        for (int i = 0; i < names.length; i++)
          TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              backgroundColor: i == current ? soft : null,
              foregroundColor: i == current ? ink : muted,
              minimumSize: const Size(48, 42),
            ),
            onPressed: () => change(i),
            child: Text(
              names[i],
              style: font(
                14,
                i == current ? FontWeight.w700 : FontWeight.w500,
                i == current ? ink : muted,
              ),
            ),
          ),
      ],
    );
ThemeData theme() {
  final shape = OutlineInputBorder(
    borderRadius: radius(15),
    borderSide: const BorderSide(color: edge),
  );
  const family = 'packages/design_system/Plex';
  final base = ThemeData(
    fontFamily: family,
    colorScheme: const ColorScheme.light(
      primary: teal,
      onSurface: ink,
      surface: Colors.white,
      error: red,
    ),
    scaffoldBackgroundColor: bg,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      fontFamily: family,
      bodyColor: ink,
      displayColor: ink,
    ),
    dividerTheme: const DividerThemeData(color: line, space: 20, thickness: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: font(21, FontWeight.w700).copyWith(fontFamily: family),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      enabledBorder: shape,
      border: shape,
      focusedBorder: shape.copyWith(
        borderSide: const BorderSide(color: teal, width: 2),
      ),
      contentPadding: const EdgeInsets.all(14),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xff17181b),
        textStyle: font(16, FontWeight.w600).copyWith(fontFamily: family),
        minimumSize: const Size(48, 52),
        animationDuration: const Duration(milliseconds: 100),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        side: const BorderSide(color: edge),
        minimumSize: const Size(48, 52),
        textStyle: font(15, FontWeight.w600).copyWith(fontFamily: family),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        textStyle: font(15, FontWeight.w600).copyWith(fontFamily: family),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
  );
}

class Sijil extends StatefulWidget {
  const Sijil(this.s, this.screen, {super.key});
  final Session s;
  final WidgetBuilder screen;
  @override
  State<Sijil> createState() => _App();
}

class _App extends State<Sijil> with WidgetsBindingObserver {
  Session get s => widget.s;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    s.addListener(_clearShared);
  }

  void _clearShared() {
    if (!s.active) {
      PaintingBinding.instance.imageCache.clear();
      unawaited(native.invokeMethod<void>('clear').catchError((_) {}));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    s.removeListener(_clearShared);
    s.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) s.pause();
    if (state == AppLifecycleState.resumed && s.active) s.retry();
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
    listenable: s,
    builder: (c, _) => MaterialApp(
      key: ValueKey(s.generation),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: theme(),
      builder: (c, w) => Stack(
        children: [
          ExcludeSemantics(excluding: s.locked, child: w!),
          if (s.locked)
            Positioned.fill(
              child: Material(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      sub('التحقق من الجلسة'),
                      button('إعادة المحاولة', s.retry),
                      link('خروج', s.logout),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
      home: s.active && s.data.isNotEmpty
          ? Builder(builder: widget.screen)
          : Login(s),
    ),
  );
}

Widget scroll(BuildContext c, List<Widget> children, {String? id, Session? s}) {
  final list = ListView.builder(
    key: PageStorageKey(id ?? 'body'),
    physics: const AlwaysScrollableScrollPhysics(),
    padding: EdgeInsets.fromLTRB(
      MediaQuery.sizeOf(c).width < 370 ? 16 : 20,
      14,
      MediaQuery.sizeOf(c).width < 370 ? 16 : 20,
      32,
    ),
    itemCount: children.length,
    itemBuilder: (c, i) => children[i],
  );
  return Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: s == null
          ? list
          : RefreshIndicator(onRefresh: s.retry, child: list),
    ),
  );
}

Widget shell(
  BuildContext c,
  Session s,
  int tab,
  ValueChanged<int> change,
  VoidCallback add,
  List<Widget> body,
) {
  final manager = s.manager,
      canAdd = manager || s.project['options']?.isNotEmpty == true;
  final names = [
    'الرئيسية',
    manager ? 'العمال' : 'يومياتي',
    '',
    manager ? 'المالية' : 'أموالي',
    'المزيد',
  ];
  final regular = [
    FluentIcons.home_24_regular,
    manager
        ? FluentIcons.people_24_regular
        : FluentIcons.calendar_ltr_24_regular,
    FluentIcons.add_24_regular,
    FluentIcons.wallet_24_regular,
    FluentIcons.more_horizontal_24_regular,
  ];
  final filled = [
    FluentIcons.home_24_filled,
    manager ? FluentIcons.people_24_filled : FluentIcons.calendar_ltr_24_filled,
    FluentIcons.add_24_filled,
    FluentIcons.wallet_24_filled,
    FluentIcons.more_horizontal_24_filled,
  ];
  return Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          if (s.offline)
            Material(
              color: soft,
              child: tile(
                'قديمة • آخر تحديث ${s.updated}',
                s.retry,
                detail: 'اضغط لإعادة الاتصال',
              ),
            ),
          Expanded(
            child: AnimatedSwitcher(
              duration: Duration(
                milliseconds: MediaQuery.disableAnimationsOf(c) ? 0 : 180,
              ),
              child: KeyedSubtree(
                key: ValueKey(tab),
                child: scroll(
                  c,
                  [
                    if (demo)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: badge('تجربة • بيانات مؤقتة', amber),
                      ),
                    small,
                    ...body,
                  ],
                  id: 'tab$tab',
                  s: s,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    bottomNavigationBar: DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: line)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (int i = 0; i < 5; i++)
              Expanded(
                child: i == 2
                    ? Transform.translate(
                        offset: const Offset(0, -8),
                        child: Center(
                          heightFactor: 1,
                          child: SizedBox.square(
                            dimension: 56,
                            child: IconButton.filled(
                              style: IconButton.styleFrom(backgroundColor: ink),
                              tooltip: manager ? 'إضافة حركة' : 'إجراءات حسابي',
                              onPressed: add,
                              icon: Icon(
                                canAdd
                                    ? FluentIcons.add_24_regular
                                    : FluentIcons.receipt_24_regular,
                                size: 30,
                              ),
                            ),
                          ),
                        ),
                      )
                    : Semantics(
                        selected: i == tab,
                        button: true,
                        child: InkWell(
                          onTap: () => change(i),
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 72),
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 13,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: i == tab ? soft : null,
                                    borderRadius: radius(24),
                                  ),
                                  child: Icon(
                                    i == tab ? filled[i] : regular[i],
                                    size: 24,
                                    color: i == tab ? ink : muted,
                                  ),
                                ),
                                Text(
                                  names[i],
                                  textAlign: TextAlign.center,
                                  style: font(
                                    12,
                                    i == tab
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    i == tab ? ink : muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
              ),
          ],
        ),
      ),
    ),
  );
}

void page(
  BuildContext c,
  String name,
  List<Widget> Function(BuildContext, StateSetter) content, {
  Session? session,
}) {
  Navigator.push(
    c,
    MaterialPageRoute(
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          Widget build() => Scaffold(
            appBar: AppBar(
              title: Text(name),
              leading: iconButton(
                'رجوع',
                FluentIcons.arrow_right_24_regular,
                () => Navigator.pop(c),
              ),
            ),
            body: SafeArea(child: scroll(c, content(c, set), s: session)),
          );
          return session == null
              ? build()
              : ListenableBuilder(
                  listenable: session,
                  builder: (c, _) => build(),
                );
        },
      ),
    ),
  );
}

Future<void> menu(
  BuildContext c,
  String name,
  List<(String, String, String, VoidCallback)> actions,
) async {
  final answer = await showModalBottomSheet<int>(
    context: c,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 30),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          section(
            name,
            action: iconButton(
              'إغلاق',
              FluentIcons.dismiss_24_regular,
              () => Navigator.pop(ctx),
            ),
          ),
          for (int i = 0; i < actions.length; i++)
            tile(
              actions[i].$1,
              () => Navigator.pop(ctx, i),
              image: actions[i].$2,
              detail: actions[i].$3,
            ),
        ],
      ),
    ),
  );
  if (answer != null && c.mounted) actions[answer].$4();
}

Widget hero(
  Session s,
  String caption,
  String image,
  int amount,
  List<(String, dynamic)> stats,
  String action,
  VoidCallback run, {
  String? hint,
}) => panel([
  Row(
    children: [
      art(image, 46),
      const SizedBox(width: 12),
      Expanded(child: strong(caption)),
    ],
  ),
  small,
  Wrap(
    spacing: 6,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          s.cash(amount.abs(), unit: false),
          maxLines: 1,
          style: font(34, FontWeight.w700),
        ),
      ),
      Text(s.project['currency'], style: font(17, FontWeight.w600, muted)),
    ],
  ),
  sub('لغاية ${isolate(s.to)}'),
  if (hint != null) sub(hint, amber),
  const Divider(),
  LayoutBuilder(
    builder: (c, b) {
      final stack =
          b.maxWidth < 265 || MediaQuery.textScalerOf(c).scale(15) > 19;
      final cells = [
        for (final v in stats)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              sub(v.$1),
              Text(s.cash(v.$2, unit: false), style: font(17, FontWeight.w600)),
            ],
          ),
      ];
      return stack
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: cells,
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: cells.map((e) => Expanded(child: e)).toList(),
            );
    },
  ),
  gap,
  button(action, run, outline: true),
], main: true);
Widget header(BuildContext c, Session s, String name) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    Row(
      children: [
        Expanded(child: title('هلا، $name')),
        iconButton(
          s.hidden ? 'إظهار المبالغ' : 'إخفاء المبالغ',
          s.hidden
              ? FluentIcons.eye_off_24_regular
              : FluentIcons.eye_24_regular,
          s.toggle,
        ),
      ],
    ),
    pair(
      InkWell(
        onTap: () => menu(c, 'اختر المشروع', [
          for (final p in rows(s.data['projects']))
            (
              p['name'] as String,
              'building_construction',
              p['archived'] == true ? 'مؤرشف' : '',
              () => s.refresh(projectId: p['id']),
            ),
        ]),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: sub(s.project['name'], teal)),
              const Icon(
                FluentIcons.chevron_down_24_regular,
                size: 16,
                color: teal,
              ),
            ],
          ),
        ),
      ),
      sub(pretty(s.today)),
    ),
  ],
);
Widget periods(BuildContext c, Session s) {
  final now = s.today, starts = [now, saturday(now), month(now)];
  return choices(
    ['اليوم', 'هذا الأسبوع', 'هذا الشهر', 'مخصّص'],
    s.to == now && starts.contains(s.from) ? starts.indexOf(s.from) : 3,
    (i) async {
      if (i < 3) {
        await s.refresh(start: starts[i], end: now);
        return;
      }
      final r = await showDateRangePicker(
        context: c,
        firstDate: DateTime(1900),
        lastDate: DateTime(2199),
      );
      if (r != null && c.mounted) {
        if (r.duration.inDays > 366) {
          message(c, 'اختر سنة أو أقل');
          return;
        }
        await s.refresh(start: iso(r.start), end: iso(r.end));
      }
    },
  );
}
