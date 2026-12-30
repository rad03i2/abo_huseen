import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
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
part 'pending.dart';
part 'statement.dart';
part 'ledger_cards.dart';
part 'login.dart';
part 'updates.dart';
part 'communication.dart';
part 'chat_media.dart';
part 'chat_people.dart';
part 'group_tools.dart';
part 'receipts.dart';
part 'accounts.dart';
part 'app_lock.dart';
part 'voice_room.dart';
part 'direct.dart';
part 'invitations.dart';

const bg = Color(0xfff4f7f8),
    ink = Color(0xff151619),
    muted = Color(0xff555c65),
    line = Color(0xffe8eaed),
    soft = Color(0xfff0f1f3),
    teal = Color(0xff006d73),
    green = Color(0xff126744),
    amber = Color(0xff924c09),
    red = Color(0xffb4232c),
    edge = Color(0xff81858b);
// The three illustrations correspond to reinforcement of the actual elements.
const icons = [
  'rebar_footing',
  'rebar_column',
  'rebar_slab',
  'rebar_column',
  'rebar_slab',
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

/// Sound is emitted after a control accepts an activation, never on pointer
/// down, scroll, background taps, or Android's Back/Home/navigation gestures.
void playClick() =>
    unawaited(runtime.invokeMethod<void>('sound', 'touch').catchError((_) {}));
VoidCallback? clicked(VoidCallback? run) => run == null
    ? null
    : () {
        playClick();
        run();
      };

Widget button(String name, VoidCallback? run, {bool outline = false}) => outline
    ? OutlinedButton(
        onPressed: clicked(run),
        child: Text(name, textAlign: TextAlign.center),
      )
    : FilledButton(
        onPressed: clicked(run),
        child: Text(name, textAlign: TextAlign.center),
      );
Widget link(String s, VoidCallback run) =>
    TextButton(onPressed: clicked(run), child: Text(s));
Widget iconButton(String s, IconData icon, VoidCallback run) =>
    IconButton(tooltip: s, onPressed: clicked(run), icon: Icon(icon));
Widget tile(
  String name,
  VoidCallback run, {
  String? image,
  String? detail,
  Widget? end,
}) => InkWell(
  enableFeedback: false,
  onTap: clicked(run),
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
    SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (int i = 0; i < names.length; i++)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                end: 6,
                bottom: 4,
                top: 4,
              ),
              child: ChoiceChip(
                label: Text(names[i]),
                selected: current == i,
                showCheckmark: false,
                selectedColor: const Color(0xffe6f4f2),
                backgroundColor: Colors.white,
                labelStyle: font(
                  14,
                  current == i ? FontWeight.w700 : FontWeight.w500,
                  current == i ? teal : muted,
                ),
                side: BorderSide(
                  color: current == i ? teal : line,
                  width: current == i ? 2 : 1,
                ),
                shape: RoundedRectangleBorder(borderRadius: radius(14)),
                onSelected: (_) {
                  playClick();
                  change(i);
                },
              ),
            ),
        ],
      ),
    );

// The unique sequential worker code is returned to both apps. Use it for
// stable portraits, independent of screen, name changes and list filtering.
// A hashed ID fallback supports historical records that have no code.
int workerPortraitNumber(RowData w) {
  final code = (w['code'] ?? '').toString();
  final numeric = int.tryParse(
    RegExp(r'[0-9]+$').firstMatch(code)?.group(0) ?? '',
  );
  if (numeric != null) return numeric;
  return (w['id'] ?? w['name'] ?? '').toString().codeUnits.fold<int>(
    0,
    (a, b) => (a * 31 + b) & 0x7fffffff,
  );
}

int workerPortraitIndex(RowData w) => workerPortraitNumber(w) % 8;
Widget workerAvatar(RowData w, [double size = 52]) {
  if ((w['photo'] as String?)?.isNotEmpty == true)
    return profilePhoto(w['photo'], size);
  final number = workerPortraitNumber(w);
  final index = workerPortraitIndex(w);
  // Separate rotations of the background keep subsequent sets distinguishable.
  final hue = (number * 137.508) % 360;
  final background = HSLColor.fromAHSL(1, hue, .43, .92).toColor();
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: background,
      borderRadius: radius(size * .31),
      border: Border.all(color: line),
    ),
    alignment: Alignment.center,
    child: art('engineer_${index + 1}', size * .96),
  );
}

Widget actionCard(
  String label,
  String image,
  VoidCallback run, {
  Color color = teal,
}) => Expanded(
  child: Padding(
    padding: const EdgeInsets.all(3),
    child: Material(
      color: color.withValues(alpha: .07),
      borderRadius: radius(16),
      child: InkWell(
        borderRadius: radius(16),
        enableFeedback: false,
        onTap: clicked(run),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 3),
          child: Column(
            children: [
              art(image, 28),
              small,
              Text(
                label,
                textAlign: TextAlign.center,
                style: font(13, FontWeight.w600, color),
              ),
            ],
          ),
        ),
      ),
    ),
  ),
);
Widget workerIdentity(RowData w, {Widget? trailing}) => Row(
  children: [
    workerAvatar(w, 64),
    const SizedBox(width: 12),
    Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          strong(w['name']),
          if ((w['specialty'] ?? w['profile']?['specialty'])?.isNotEmpty ==
              true)
            sub(w['specialty'] ?? w['profile']['specialty']),
        ],
      ),
    ),
    if (trailing != null) trailing,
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
        enableFeedback: false,
        backgroundColor: ocean,
        textStyle: font(16, FontWeight.w600).copyWith(fontFamily: family),
        minimumSize: const Size(48, 52),
        animationDuration: const Duration(milliseconds: 100),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        enableFeedback: false,
        foregroundColor: ink,
        side: const BorderSide(color: edge),
        minimumSize: const Size(48, 52),
        textStyle: font(15, FontWeight.w600).copyWith(fontFamily: family),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        enableFeedback: false,
        minimumSize: const Size(48, 48),
        textStyle: font(15, FontWeight.w600).copyWith(fontFamily: family),
      ),
    ),
    iconButtonTheme: const IconButtonThemeData(
      style: ButtonStyle(enableFeedback: false),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: radius(28)),
      titleTextStyle: font(19, FontWeight.w700).copyWith(fontFamily: family),
      contentTextStyle: font(
        15,
        FontWeight.w500,
        muted,
      ).copyWith(fontFamily: family, height: 1.6),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      dragHandleColor: Color(0xffcfdddc),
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
  var navigation = GlobalKey<NavigatorState>();
  static const network = MethodChannel('iq.sijil/network');
  Session get s => widget.s;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!demo)
      network.setMethodCallHandler((call) async {
        if (mounted) s.networkChanged(call.method == 'online');
      });
    s.addListener(_clearShared);
    unawaited(s.restore());
  }

  int _clearedGeneration = -1;
  void _clearShared() {
    if (!s.active && _clearedGeneration != s.generation) {
      _clearedGeneration = s.generation;
      navigation = GlobalKey<NavigatorState>();
      PaintingBinding.instance.imageCache.clear();
      unawaited(native.invokeMethod<void>('clear').catchError((_) {}));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (!demo) network.setMethodCallHandler(null);
    s.removeListener(_clearShared);
    s.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) s.pause();
    if (state == AppLifecycleState.resumed) s.resume();
  }

  @override
  Widget build(BuildContext c) => ListenableBuilder(
    listenable: s,
    builder: (c, _) => MaterialApp(
      key: ValueKey(s.generation),
      navigatorKey: navigation,
      title: s.manager ? 'المدير' : 'العامل',
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: theme(),
      builder: (c, w) => _Gate(
        key: ValueKey(s.auth['username']),
        navigation: navigation,
        s: s,
        child: Stack(
          children: [
            ExcludeSemantics(excluding: s.locked, child: w!),
            if (s.locked)
              Positioned.fill(
                child: Material(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        sub('الاتصال بالحساب'),
                        button('إعادة المحاولة', s.retry),
                        link('خروج', s.logout),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      home: s.restoring && s.data.isEmpty
          ? Scaffold(
              body: SafeArea(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (s.offline) ...[
                        const Icon(
                          Icons.cloud_off_rounded,
                          size: 36,
                          color: teal,
                        ),
                        gap,
                        sub('اتصل بالإنترنت أول مرة لحفظ نسخة على هذا الهاتف'),
                        gap,
                      ],
                      if (s.offline) button('إعادة المحاولة', s.restore),
                      if (s.offline) link('تسجيل الخروج', s.logout),
                    ],
                  ),
                ),
              ),
            )
          : s.active && s.data.isNotEmpty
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
          if (s.offline || s.pendingWork.isNotEmpty || s.storageProblem)
            syncStrip(c, s),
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
                              style: IconButton.styleFrom(
                                backgroundColor: teal,
                              ),
                              tooltip: manager ? 'إضافة حركة' : 'إجراءات حسابي',
                              onPressed: clicked(add),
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
                          enableFeedback: false,
                          onTap: clicked(() => change(i)),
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
                                    color: i == tab
                                        ? const Color(0xffdcf0ec)
                                        : null,
                                    borderRadius: radius(24),
                                  ),
                                  child: Icon(
                                    i == tab ? filled[i] : regular[i],
                                    size: 24,
                                    color: i == tab ? teal : muted,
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
                                    i == tab ? teal : muted,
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
  Widget Function(BuildContext)? action,
}) {
  Navigator.push(
    c,
    MaterialPageRoute(
      builder: (c) => StatefulBuilder(
        builder: (c, set) {
          Widget build() => Scaffold(
            appBar: AppBar(
              title: Text(name),
              actions: [if (action != null) action(c)],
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
  Widget? avatar,
  bool total = false,
  String? personName,
}) => ledgerHero(
  s,
  caption,
  image,
  amount,
  stats,
  action,
  run,
  hint: hint,
  avatar: avatar,
  total: total,
  personName: personName,
);
Widget header(
  BuildContext c,
  Session s,
  String name, {
  VoidCallback? createProject,
}) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    Row(
      children: [
        Expanded(child: title('هلا، ${s.data["display"] ?? name}')),
        countButton(
          'الإشعارات',
          Icons.notifications_none_rounded,
          s.unread,
          () => openCommunication(c, s, false),
        ),
        countButton(
          'المحادثة الجماعية',
          Icons.send_rounded,
          s.chatUnread,
          () => openCommunication(c, s, true),
        ),
        countButton(
          s.manager ? 'رسائل العمال' : 'رسائل الإدارة',
          Icons.mark_chat_unread_outlined,
          (s.communication['directUnread'] as num?)?.toInt() ?? 0,
          () => openDirectInbox(c, s),
        ),
        if (s.manager)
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
      !s.manager
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: sub(s.project['name'], teal)),
                  iconButton(
                    s.hidden ? 'إظهار المبالغ' : 'إخفاء المبالغ',
                    s.hidden
                        ? FluentIcons.eye_off_24_regular
                        : FluentIcons.eye_24_regular,
                    s.toggle,
                  ),
                ],
              ),
            )
          : InkWell(
              enableFeedback: false,
              onTap: clicked(
                () => menu(c, 'اختر المشروع', [
                  for (final p in rows(s.data['projects']))
                    (
                      p['name'] as String,
                      'building_construction',
                      p['id'] == s.project['id']
                          ? 'الموقع الحالي'
                          : p['archived'] == true
                          ? 'مؤرشف'
                          : '',
                      () async {
                        try {
                          await s.refresh(
                            projectId: p['id'],
                            start: s.today,
                            end: s.today,
                          );
                        } catch (_) {
                          if (c.mounted)
                            message(c, 'تعذر فتح المشروع، حاول مجدداً');
                        }
                      },
                    ),
                  if (createProject != null && managesTeam(s))
                    (
                      'إنشاء مشروع جديد',
                      'building_construction',
                      'مشروع فارغ بعمال وحسابات مستقلة',
                      createProject,
                    ),
                ]),
              ),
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
      sub(
        '${week[(dt(s.today).weekday + 1) % 7]}، ${isolate(dateDisplay(s.today).substring(0, 5).replaceAll('-', '/'))}',
      ),
    ),
  ],
);
Widget periods(BuildContext c, Session s) {
  final now = s.today, starts = [now, saturday(now), month(now)];
  final earlier =
      s.availableMonths.where((m) => m.compareTo(month(now)) < 0).toList()
        ..sort((a, b) => b.compareTo(a));
  final names = [
    'اليوم',
    'هذا الأسبوع',
    'هذا الشهر',
    ...earlier.map(
      (d) =>
          'شهر ${dt(d).month}${dt(d).year == dt(now).year ? '' : ' / ${dt(d).year}'}',
    ),
    'مخصّص',
  ];
  final i = s.periodChoice;
  final old = earlier.indexOf(s.from);
  final inferred = s.to == now && starts.contains(s.from)
      ? starts.indexOf(s.from)
      : old >= 0 && s.to == shift(month(s.from, 1), -1)
      ? old + 3
      : names.length - 1;
  final selected = i == 0 && s.from == now && s.to == now
      ? 0
      : i == 1 && s.from == starts[1] && s.to == now
      ? 1
      : i == 2 && s.from == starts[2] && s.to == now
      ? 2
      : inferred;
  return choices(names, selected, (i) async {
    try {
      if (i < 3) {
        s.periodChoice = i;
        await s.refresh(start: starts[i], end: now);
        return;
      }
      if (i < names.length - 1) {
        s.periodChoice = -1;
        final d = earlier[i - 3];
        await s.refresh(start: d, end: shift(month(d, 1), -1));
        return;
      }
      final r = await showDateRangePicker(
        context: c,
        firstDate: DateTime(1900),
        lastDate: DateTime(2199),
      );
      if (r != null && c.mounted) {
        playClick();
        if (r.duration.inDays > 366) {
          message(c, 'اختر سنة أو أقل');
          return;
        }
        s.periodChoice = -1;
        await s.refresh(start: iso(r.start), end: iso(r.end));
      }
    } catch (e) {
      if (c.mounted) message(c, 'تعذر تحديث الفترة، جرّب مجدداً');
    }
  });
}

String dayState(dynamic state) => state == null
    ? 'غير مسجّل'
    : state.toString().startsWith('إجازة')
    ? 'يومية سابقة'
    : state.toString();
