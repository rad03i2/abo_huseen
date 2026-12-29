part of 'design_system.dart';

Widget countButton(String label, IconData icon, int count, VoidCallback run) =>
    Semantics(
      label: '$label، $count غير مقروء',
      button: true,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (icon == Icons.send_rounded)
            IconButton(
              tooltip: label,
              onPressed: clicked(run),
              icon: const Icon(
                Icons.send_rounded,
                textDirection: TextDirection.ltr,
              ),
            )
          else
            iconButton(label, icon, run),
          if (count > 0)
            Positioned(
              top: 0,
              right: 0,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  constraints: const BoxConstraints(minWidth: 19),
                  decoration: BoxDecoration(
                    color: red,
                    borderRadius: radius(12),
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: Text(
                    count > 99 ? '99+' : '$count',
                    textAlign: TextAlign.center,
                    style: font(10, FontWeight.w700, Colors.white),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
void openCommunication(
  BuildContext c,
  Session s,
  bool chat, {
  bool staff = false,
}) {
  if (demo) {
    message(c, 'هذه الميزة متاحة في النسخة السحابية');
    return;
  }
  Navigator.push(
    c,
    MaterialPageRoute(
      builder: (_) =>
          _Communication(s, chat, s.project['id']?.toString() ?? '', staff),
    ),
  );
}

class _Communication extends StatefulWidget {
  const _Communication(this.s, this.chat, this.project, this.staff);
  final bool staff;
  final Session s;
  final bool chat;
  final String project;
  @override
  State<_Communication> createState() => _CommunicationState();
}

class _CommunicationState extends State<_Communication>
    with WidgetsBindingObserver {
  final text = TextEditingController();
  final scrollController = ScrollController();
  final older = <RowData>[];
  final gallery = <String, dynamic>{};
  final media = <int, Future<_AudioData>>{};
  final position = ValueNotifier<int>(0);
  final visible = <int, BuildContext>{};
  final viewport = GlobalKey();
  Timer? visibilityCheck;
  int playingDuration = 0;
  int playbackEpoch = 0;
  bool checkingPosition = false;
  void retryMedia(int id) => setState(() => media.remove(id));
  void scheduleMark() {
    if (!chat || !valid || !mounted) return;
    visibilityCheck?.cancel();
    visibilityCheck = Timer(
      const Duration(milliseconds: 180),
      () => unawaited(mark()),
    );
  }

  int visibleThrough() {
    if (ModalRoute.of(context)?.isCurrent != true ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed)
      return 0;
    final area = viewport.currentContext?.findRenderObject();
    if (area is! RenderBox || !area.hasSize) return 0;
    visible.removeWhere((_, v) => !v.mounted);
    int through = 0;
    for (final pair in visible.entries) {
      final box = pair.value.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final bottom = box
          .localToGlobal(Offset(0, box.size.height), ancestor: area)
          .dy;
      if (bottom >= 8 && bottom <= area.size.height + 1 && pair.key > through)
        through = pair.key;
    }
    return through;
  }

  bool busy = false, loading = true, marking = false, more = true;
  String? error, pendingKey, pendingText;
  int marked = 0;
  Session get s => widget.s;
  bool get chat => widget.chat;
  late final int sessionId;
  bool retryRead = false;
  bool get valid =>
      s.active &&
      s.generation == sessionId &&
      s.project['id'] == widget.project;
  String get listKey => chat ? 'messages' : 'notices';
  List<RowData> get items {
    final by = <int, RowData>{};
    for (final e in [...older, ...rows(room[listKey])]) {
      if ((chat || e['kind'] != 'chat') && e['seq'] is num)
        by[(e['seq'] as num).toInt()] = e;
    }
    return by.values.toList()
      ..sort((a, b) => (b['seq'] as num).compareTo(a['seq'] as num));
  }

  @override
  void initState() {
    super.initState();
    sessionId = s.generation;
    s.addListener(changed);
    WidgetsBinding.instance.addObserver(this);
    if (chat) {
      scrollController.addListener(scheduleMark);
      visibleRoom(true);
    }
    if (chat)
      poll = Timer.periodic(const Duration(milliseconds: 2400), (_) async {
        if (!mounted ||
            !valid ||
            ModalRoute.of(context)?.isCurrent != true ||
            busy ||
            polling ||
            marking ||
            WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed)
          return;
        polling = true;
        try {
          await load();
        } finally {
          polling = false;
        }
      });
    loading = items.isEmpty;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !valid) return;
      await mark();
      if (mounted && valid) await load();
    });
  }

  @override
  void dispose() {
    if (chat) {
      visibleRoom(false);
      typing(false);
    }
    s.removeListener(changed);
    WidgetsBinding.instance.removeObserver(this);
    poll?.cancel();
    timer?.cancel();
    searchTimer?.cancel();
    player?.cancel();
    visibilityCheck?.cancel();
    position.dispose();
    playbackEpoch++;
    focus.dispose();
    if (capturing)
      unawaited(
        runtime.invokeMethod<void>('finishVoice', false).catchError((_) {}),
      );
    if (playing != null)
      unawaited(runtime.invokeMethod<void>('stopVoice').catchError((_) {}));
    text.dispose();
    scrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      scheduleMark();
      if (chat && ModalRoute.of(context)?.isCurrent == true) visibleRoom(true);
    }
    if (chat && state == AppLifecycleState.paused) typing(false);
    if (state == AppLifecycleState.paused && mounted) {
      player?.cancel();
      playbackEpoch++;
      if (capturing) unawaited(finish(false));
      if (playing != null) setState(() => playing = null);
    }
  }

  void changed() {
    if (!mounted) return;
    setState(() {});
    if (valid)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(mark());
      });
  }

  Future<void> load() async {
    try {
      await action('comm');
      if (retryRead) {
        retryRead = false;
        marked = 0;
      }
      if (mounted) {
        setState(() {
          loading = false;
          error = null;
        });
        unawaited(mark());
      }
    } catch (e) {
      if (mounted)
        setState(() {
          loading = false;
          error = e is String ? e : 'تعذر الاتصال';
        });
    }
  }

  Future<void> mark() async {
    if (!mounted || !valid || marking || items.isEmpty) return;
    final through = chat
        ? visibleThrough()
        : (items.first['seq'] as num).toInt();
    if (through <= marked || !chat && s.unread == 0) return;
    if (chat &&
        rows(
          room['readers'],
        ).any((m) => m['mine'] == true && m['lastSeq'] >= through)) {
      marked = through;
      return;
    }
    marked = through;
    marking = true;
    try {
      await action(chat ? 'chatRead' : 'commRead', args: {'through': through});
    } catch (e) {
      if (chat) retryRead = true;
      if (mounted && !chat) message(context, 'تعذر تعليم الإشعارات كمقروءة');
    } finally {
      marking = false;
      if (mounted) {
        setState(() {});
        if (!chat && valid && items.isNotEmpty && items.first['seq'] > marked)
          unawaited(mark());
      }
    }
  }

  Future<void> loadOlder() async {
    if (busy || items.isEmpty) return;
    setState(() => busy = true);
    try {
      final r = await action(
        'comm',
        args: {(chat ? 'beforeMessage' : 'beforeNotice'): items.last['seq']},
      );
      final page = rows(r[listKey]);
      if (mounted)
        setState(() {
          gallery.addAll(Map<String, dynamic>.from(r['photos'] ?? {}));
          older.addAll(page);
          more = page.length == 60;
        });
    } catch (e) {
      if (mounted) message(context, 'تعذر تحميل السابق');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  final focus = FocusNode();
  final tags = <String>{};
  final local = <int, RowData>{};
  RowData? reply;
  int? expanded, playing;
  Timer? timer, searchTimer, poll, player;
  int seconds = 0;
  String? recording, photo;
  bool capturing = false, polling = false;
  List<String> suggestions = [];
  RowData staffData = {};
  RowData get room => widget.staff ? staffData : s.communication;
  Future<RowData> action(String name, {RowData args = const {}}) async {
    if (!widget.staff)
      return s.commAction(name, projectId: widget.project, args: args);
    final op = name == 'comm'
        ? 'staffComm'
        : name.replaceFirst('chat', 'staff');
    final result = await s.call({
      'action': op,
      'project': widget.project,
      'args': {...args, 'splitInbox': true},
    });
    if (mounted && valid && args['beforeMessage'] == null) {
      setState(() => staffData = result);
    }
    return result;
  }

  Future<RowData> extra(String kind, RowData args) => s.call({
    'action': '${widget.staff ? 'staff' : 'chat'}$kind',
    'project': widget.project,
    'args': args,
  });
  void visibleRoom(bool on) {
    unawaited(
      runtime
          .invokeMethod<void>(
            'viewingRoom',
            on ? '${widget.project}:${widget.staff}' : '',
          )
          .catchError((_) {}),
    );
  }

  DateTime? lastKey;
  void typing(bool on) {
    if (!valid || room['quiet'] == true) return;
    final now = DateTime.now();
    if (on && lastKey != null && now.difference(lastKey!).inSeconds < 3) return;
    if (!on && lastKey == null) return;
    lastKey = on ? now : null;
    unawaited(
      extra('Typing', {'active': on}).then<void>((_) {}).catchError((_) {}),
    );
  }

  void query(String value) {
    typing(value.trim().isNotEmpty);
    searchTimer?.cancel();
    setState(() => suggestions = []);
    final token = RegExp(
      r'(?:^|\s)@([^@\s]{1,40})$',
    ).firstMatch(value)?.group(1);
    if (token == null) return;
    searchTimer = Timer(const Duration(milliseconds: 260), () async {
      try {
        final result = await extra('Names', {'prefix': token});
        if (mounted && valid && text.text == value)
          setState(() => suggestions = List<String>.from(result['names']));
      } catch (_) {}
    });
  }

  void mention(String name) {
    final next = text.text.substring(0, text.text.lastIndexOf('@')) + '@$name ';
    if (next.length > 2000) return;
    text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    setState(() {
      suggestions = [];
      tags.add(name);
    });
    focus.requestFocus();
  }

  Future<void> send() async {
    if (room['quiet'] == true) return;
    final msg = text.text.trim();
    if (busy ||
        capturing ||
        !valid ||
        msg.isEmpty && photo == null && recording == null)
      return;
    if (msg.length > 2000) return;
    final payload = <String, dynamic>{
      'message': msg,
      if (reply != null) 'reply': reply!['seq'],
      if (tags.isNotEmpty)
        'mentions': tags.where((n) => msg.contains('@$n')).take(12).toList(),
      if (photo != null || recording != null) ...{
        'media': photo ?? recording,
        'mediaType': photo != null ? 'photo' : 'voice',
      },
    };
    final signature = jsonEncode(payload);
    if (pendingText != signature) {
      pendingKey = operationId();
      pendingText = signature;
    }
    setState(() => busy = true);
    try {
      final res = await action(
        'chatSend',
        args: {...payload, 'key': pendingKey},
      );
      if (!mounted || !valid) return;
      if (res['queued'] != true)
        unawaited(
          runtime.invokeMethod<void>('sound', 'sent').catchError((_) {}),
        );
      lastKey = null;
      text.clear();
      setState(() {
        reply = null;
        photo = null;
        recording = null;
        pendingKey = null;
        pendingText = null;
        suggestions = [];
        tags.clear();
      });
      if (res['queued'] == true)
        message(context, 'ستُرسل الرسالة عند عودة الاتصال');
      if (scrollController.hasClients)
        scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 190),
          curve: Curves.easeOut,
        );
      unawaited(mark());
    } catch (e) {
      if (mounted)
        message(context, e is String ? e : 'تعذّر الإرسال، حاول مجددًا');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> attach() async {
    setState(() => busy = true);
    try {
      final bytes = await runtime.invokeMethod<String>('chatPhoto');
      if (mounted && valid && bytes != null) setState(() => photo = bytes);
    } catch (_) {
      if (mounted) message(context, 'تعذّر إرفاق الصورة');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> startRecording() async {
    if (busy || capturing) return;
    setState(() => busy = true);
    try {
      await runtime.invokeMethod('recordVoice');
      if (!mounted || !valid) {
        await runtime.invokeMethod('finishVoice', false);
        return;
      }
      setState(() {
        player?.cancel();
        playbackEpoch++;
        capturing = true;
        seconds = 0;
        playing = null;
      });
      timer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return;
        setState(() => seconds++);
        if (seconds >= 60) unawaited(finish(true));
      });
    } catch (_) {
      if (mounted) message(context, 'تعذّر التسجيل. تأكد من إذن الميكروفون');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> finish(bool keep) async {
    if (!capturing) return;
    timer?.cancel();
    setState(() {
      capturing = false;
      busy = true;
    });
    try {
      final bytes = await runtime.invokeMethod<String>('finishVoice', keep);
      if (!mounted || !keep) return;
      if (bytes == null) {
        message(context, 'لم يكتمل التسجيل');
        return;
      }
      setState(() => recording = bytes);
    } catch (_) {
      if (mounted) message(context, 'تعذّر حفظ التسجيل');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> listen(int seq, Uint8List bytes) async {
    final version = ++playbackEpoch;
    player?.cancel();
    position.value = 0;
    final stop = playing == seq;
    setState(() => playing = null);
    try {
      if (stop) {
        await runtime.invokeMethod('stopVoice');
        return;
      }
      final ms = await runtime.invokeMethod<int>('playVoice', bytes);
      if (!mounted || version != playbackEpoch || !valid) {
        if (!mounted || !valid) await runtime.invokeMethod('stopVoice');
        return;
      }
      setState(() {
        playing = seq;
        playingDuration = ms ?? 0;
      });
      player = Timer.periodic(const Duration(milliseconds: 90), (t) async {
        if (checkingPosition) return;
        checkingPosition = true;
        var value = -1;
        try {
          value = await runtime.invokeMethod<int>('voicePosition') ?? -1;
        } catch (_) {
        } finally {
          checkingPosition = false;
        }
        if (!mounted || version != playbackEpoch) {
          t.cancel();
          return;
        }
        if (value < 0 || value >= playingDuration) {
          t.cancel();
          position.value = 0;
          setState(() => playing = null);
        } else {
          position.value = value;
        }
      });
    } catch (_) {
      if (mounted && version == playbackEpoch)
        message(context, 'تعذر تشغيل التسجيل');
    }
  }

  Future<void> zoom(Uint8List data) async {
    await showDialog<void>(
      context: context,
      builder: (c) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                maxScale: 5,
                child: Image.memory(
                  data,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) =>
                      Center(child: sub('تعذر عرض الصورة', Colors.white)),
                ),
              ),
            ),
            const SafeArea(child: CloseButton(color: Colors.white)),
          ],
        ),
      ),
    );
    if (mounted) scheduleMark();
  }

  void chooseReply(RowData e) {
    if (room["quiet"] == true) return;
    if (busy) return;
    setState(() => reply = e);
    focus.requestFocus();
  }

  Future<void> react(RowData e, String emoji) async {
    if (busy || !valid) return;
    final selected = rows(
      e['reactions'],
    ).any((r) => r['mine'] == true && r['emoji'] == emoji);
    try {
      final answer = await action(
        'chatReact',
        args: {
          'seq': e['seq'],
          'reaction': selected ? '' : emoji,
          'beforeMessage': e['seq'] + 1,
        },
      );
      if (!mounted || !valid) return;
      final updated = rows(
        answer['messages'],
      ).where((m) => m['seq'] == e['seq']).firstOrNull;
      if (updated != null) {
        setState(() => local[e['seq']] = updated);
        await load();
        if (mounted && rows(room['messages']).any((m) => m['seq'] == e['seq']))
          setState(() => local.remove(e['seq']));
      }
    } catch (_) {
      if (mounted) message(context, 'تعذّر تحديث التفاعل');
    }
  }

  void menu(RowData e) {
    if (room["quiet"] == true) return;
    s.effect('reaction');
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              children: [
                for (final symbol in const ['👍', '❤️', '😂', '👏', '😮', '😢'])
                  IconButton(
                    tooltip: symbol,
                    onPressed: () {
                      Navigator.pop(c);
                      unawaited(react(e, symbol));
                    },
                    icon: Text(symbol, style: const TextStyle(fontSize: 25)),
                  ),
              ],
            ),
            ListTile(
              leading: const Icon(Icons.reply_rounded),
              title: strong('رد'),
              onTap: () {
                Navigator.pop(c);
                chooseReply(e);
              },
            ),
            if (rows(e['reactions']).isNotEmpty)
              ListTile(
                leading: const Icon(Icons.emoji_emotions_outlined),
                title: strong('التفاعلات'),
                onTap: () {
                  Navigator.pop(c);
                  reactors(e);
                },
              ),
            ListTile(
              leading: const Icon(Icons.visibility_outlined),
              title: strong('شاهد الرسالة • ${seen(e).length}'),
              onTap: () {
                Navigator.pop(c);
                peopleSheet('شاهد الرسالة', seen(e));
              },
            ),
            small,
          ],
        ),
      ),
    );
  }

  void members() => peopleSheet(
    s.data['supervisor'] == true && !widget.staff
        ? 'صلاحيات اتصال العمال'
        : 'الأعضاء',
    rows(room['members']),
    grants: !widget.staff,
    manage: true,
  );

  Widget quote(RowData e) => Container(
    constraints: const BoxConstraints(maxWidth: 360),
    margin: const EdgeInsets.only(bottom: 5),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: teal.withValues(alpha: .07),
      borderRadius: radius(9),
      border: const BorderDirectional(start: BorderSide(color: teal, width: 3)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${e["name"]}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: font(12, FontWeight.w700, teal),
        ),
        Text(
          '${e["message"]}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: font(13, FontWeight.w500, muted),
        ),
      ],
    ),
  );
  Widget bodyText(RowData e) {
    final names = List<String>.from(e['mentions'] ?? []);
    final value = e['message'] as String;
    if (names.isEmpty)
      return Text(value, style: font(15).copyWith(height: 1.42));
    final re = RegExp(names.map((n) => RegExp.escape('@$n')).join('|'));
    final spans = <InlineSpan>[];
    var i = 0;
    for (final match in re.allMatches(value)) {
      spans.add(TextSpan(text: value.substring(i, match.start)));
      spans.add(
        TextSpan(text: match.group(0), style: font(15, FontWeight.w700, teal)),
      );
      i = match.end;
    }
    spans.add(TextSpan(text: value.substring(i)));
    return Text.rich(
      TextSpan(children: spans),
      style: font(15).copyWith(height: 1.42),
    );
  }

  bool joining = false;
  Future<void> joinRoom(String? meeting) async {
    if (!valid || busy || joining || capturing) return;
    joining = true;
    try {
      if (meeting == null &&
          !await confirm(
            context,
            'مكالمة صوتية جماعية',
            'سيرن هاتف أعضاء المجموعة. تبدأ بالصوت فقط، وتستطيع تشغيل الكاميرا لاحقًا. قد تظهر عناوين الشبكة للمشاركين. أبقِ التطبيق مفتوحًا.',
            ok: 'بدء المكالمة',
          ))
        return;
      if (!mounted || !valid) return;
      if (playing != null) await listen(playing!, Uint8List(0));
      if (!mounted || !valid) return;
      typing(false);
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              _VoiceRoom(s, widget.project, widget.staff, meeting: meeting),
        ),
      );
      if (mounted && valid) await load();
    } finally {
      joining = false;
    }
  }

  Widget invitation(RowData e) {
    final active = room['meeting'] == e['meeting'];
    return Center(
      child: Container(
        key: ValueKey('meeting-${e['seq']}'),
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: active ? const Color(0xffdbf5ed) : Colors.white,
          borderRadius: radius(18),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              active ? Icons.phone_in_talk_rounded : Icons.call_end_rounded,
              color: active ? teal : muted,
              size: 20,
            ),
            const SizedBox(width: 9),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e['message'], style: font(14, FontWeight.w600)),
                  sub(active ? 'مكالمة جارية' : 'انتهت المكالمة'),
                ],
              ),
            ),
            if (active) ...[
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => joinRoom(e['meeting']),
                child: const Text('انضمام'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget bubble(RowData raw) {
    final e = local[raw['seq']] ?? raw;
    if (e['meeting'] != null) return invitation(e);
    final mine = e['mine'] == true, id = e['seq'] as int;
    final reactions = rows(e['reactions']);
    return Dismissible(
      key: ValueKey('chat-$id'),
      direction: DismissDirection.horizontal,
      dismissThresholds: const {
        DismissDirection.startToEnd: .2,
        DismissDirection.endToStart: .2,
      },
      background: const Align(
        alignment: AlignmentDirectional.centerStart,
        child: Icon(Icons.reply_rounded, color: teal),
      ),
      secondaryBackground: const Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Icon(Icons.reply_rounded, color: teal),
      ),
      confirmDismiss: (_) async {
        chooseReply(e);
        return false;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => expanded = expanded == id ? null : id),
        onLongPress: () => menu(e),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Column(
            crossAxisAlignment: mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              if (expanded == id)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: sub(isolate(stamp(e['created']))),
                ),
              Row(
                textDirection: mine ? TextDirection.ltr : TextDirection.rtl,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (!mine) ...[
                    SizedBox.square(
                      dimension: 30,
                      child: FittedBox(child: avatar(e)),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Container(
                      constraints: BoxConstraints(
                        maxWidth: (MediaQuery.sizeOf(context).width * .77)
                            .clamp(120, 510)
                            .toDouble(),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: mine ? const Color(0xffd8f2eb) : Colors.white,
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(17),
                          topRight: const Radius.circular(17),
                          bottomLeft: Radius.circular(mine ? 4 : 17),
                          bottomRight: Radius.circular(mine ? 17 : 4),
                        ),
                        border: Border.all(
                          color: mine ? const Color(0xffcdeae2) : line,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!mine)
                            Text(
                              '${e['name']}${e['manager'] == true
                                  ? e['supervisor'] == true
                                        ? '  •  مشرف'
                                        : '  •  المدير'
                                  : ''}',
                              style: font(12, FontWeight.w700, teal),
                            ),
                          if (e['quote'] != null) quote(e['quote']),
                          if (e['mediaType'] != null) inlineMedia(e),
                          if (e['mediaType'] == null ||
                              ![
                                '📷 صورة',
                                '🎙 رسالة صوتية',
                              ].contains(e['message']))
                            bodyText(e),
                          if (reactions.isNotEmpty)
                            Wrap(
                              spacing: 4,
                              children: [
                                for (final r in reactions)
                                  InkWell(
                                    onTap: () => reactors(e),
                                    child: Container(
                                      margin: const EdgeInsets.only(top: 5),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: r['mine'] == true
                                            ? const Color(0xffbae4db)
                                            : bg,
                                        borderRadius: radius(20),
                                      ),
                                      child: Text(
                                        '${r['emoji']} ${r['n']}',
                                        style: font(12),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              readFaces(e),
            ],
          ),
        ),
      ),
    );
  }

  Widget composer() => Material(
    color: Colors.white,
    elevation: 2,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (suggestions.isNotEmpty)
            SizedBox(
              height: 45,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final n in suggestions)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: ActionChip(
                        label: Text('@$n'),
                        onPressed: () => mention(n),
                      ),
                    ),
                ],
              ),
            ),
          if (reply != null)
            Row(
              children: [
                Expanded(child: quote(reply!)),
                CloseButton(onPressed: () => setState(() => reply = null)),
              ],
            ),
          if (capturing)
            Row(
              children: [
                IconButton(
                  tooltip: 'إلغاء التسجيل',
                  icon: const Icon(Icons.delete_outline, color: red),
                  onPressed: () => finish(false),
                ),
                const Icon(Icons.mic, color: red),
                const SizedBox(width: 6),
                Text('تسجيل • $seconds ث'),
                const Spacer(),
                TextButton.icon(
                  onPressed: () => finish(true),
                  icon: const Icon(Icons.stop_circle),
                  label: const Text('إنهاء التسجيل'),
                ),
              ],
            )
          else ...[
            if (photo != null || recording != null)
              Row(
                children: [
                  if (photo != null)
                    ClipRRect(
                      borderRadius: radius(12),
                      child: Image.memory(
                        base64Decode(photo!),
                        height: 64,
                        width: 86,
                        fit: BoxFit.cover,
                      ),
                    )
                  else
                    TextButton.icon(
                      onPressed: () async {
                        try {
                          await listen(-1, base64Decode(recording!));
                        } catch (_) {
                          if (mounted) message(context, 'تعذّر التشغيل');
                        }
                      },
                      icon: Icon(
                        playing == -1 ? Icons.stop_circle : Icons.play_circle,
                      ),
                      label: Text('معاينة • $seconds ث'),
                    ),
                  const Spacer(),
                  CloseButton(
                    onPressed: () {
                      if (playing == -1)
                        unawaited(runtime.invokeMethod<void>('stopVoice'));
                      setState(() {
                        photo = recording = null;
                        playing = null;
                      });
                    },
                  ),
                ],
              ),
            Row(
              children: [
                if (photo == null && recording == null)
                  IconButton(
                    tooltip: 'إرفاق صورة',
                    onPressed: busy ? null : attach,
                    icon: const Icon(Icons.image_outlined, color: teal),
                  ),
                Expanded(
                  child: TextField(
                    controller: text,
                    focusNode: focus,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 2000,
                    enabled: !busy,
                    onChanged: query,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: bg,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: radius(24),
                        borderSide: BorderSide.none,
                      ),
                      hintText: 'اكتب رسالة…',
                      counterText: '',
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                if (text.text.trim().isEmpty &&
                    recording == null &&
                    photo == null)
                  IconButton.filled(
                    tooltip: 'تسجيل صوتي',
                    onPressed: busy ? null : startRecording,
                    icon: const Icon(Icons.mic_rounded),
                  )
                else
                  IconButton.filled(
                    tooltip: 'إرسال الرسالة',
                    onPressed: busy ? null : send,
                    icon: busy
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : const Icon(Icons.send_rounded),
                  ),
              ],
            ),
          ],
        ],
      ),
    ),
  );
  Widget avatar(RowData e) =>
      (room['photos']?[e['portraitKey']] ?? gallery[e['portraitKey']]) != null
      ? profilePhoto(
          room['photos']?[e['portraitKey']] ?? gallery[e['portraitKey']],
          43,
        )
      : e['manager'] == true
      ? Container(
          width: 43,
          height: 43,
          decoration: BoxDecoration(
            color: const Color(0xffdce8e6),
            borderRadius: radius(14),
          ),
          child: art('role_manager', 41),
        )
      : workerAvatar(e, 43);
  @override
  Widget build(BuildContext c) {
    final pending = chat && !widget.staff
        ? s.pendingWork.reversed
              .where(
                (q) =>
                    q['project'] == widget.project && q['action'] == 'chatSend',
              )
              .toList()
        : <RowData>[];
    final all = items;
    if (chat && all.isNotEmpty && all.first['seq'] > marked) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) scheduleMark();
      });
    }
    return Scaffold(
      appBar: AppBar(
        leading: iconButton(
          'رجوع',
          FluentIcons.arrow_right_24_regular,
          () => Navigator.pop(c),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.staff
                  ? 'مجموعة المشرفين'
                  : chat
                  ? 'مجموعة المشروع'
                  : 'الإشعارات',
              style: font(17, FontWeight.w700),
            ),
            Text(
              chat &&
                      room['typing'] is List &&
                      (room['typing'] as List).isNotEmpty
                  ? "${(room['typing'] as List).take(2).join('، ')} يكتب…"
                  : '${s.project['name'] ?? ''}${chat ? ' • ${room['memberCount'] ?? 0} أعضاء' : ''}',
              style: font(12, FontWeight.w500, muted),
            ),
          ],
        ),
        actions: [
          if (!chat && valid) link('سجل الحركات', () => openReceipts(c, s)),
          if (chat && room['members'] != null)
            IconButton(
              tooltip: 'الأعضاء',
              onPressed: members,
              icon: const Icon(Icons.people_outline_rounded),
            ),
          if (chat &&
              (room['canStart'] == true ||
                  room['callActive'] == true ||
                  s.manager && room['canStart'] == null))
            IconButton(
              tooltip: room['callActive'] == true
                  ? 'انضمام إلى المكالمة'
                  : 'مكالمة صوتية جماعية',
              icon: Icon(
                room['callActive'] == true
                    ? Icons.phone_in_talk_rounded
                    : Icons.call_outlined,
                color: teal,
              ),
              onPressed: !valid || busy || capturing
                  ? null
                  : () => joinRoom(room['meeting']),
            ),
        ],
      ),
      body: SafeArea(
        child: !valid
            ? Center(child: sub('تغيّر المشروع أو الحساب'))
            : Column(
                children: [
                  if (loading) const LinearProgressIndicator(),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(
                        error!,
                        style: font(14, FontWeight.w500, red),
                      ),
                    ),
                  Expanded(
                    child: all.isEmpty && pending.isEmpty && !loading
                        ? Center(
                            child: empty(
                              chat
                                  ? 'ابدأ المحادثة مع فريقك'
                                  : 'لا توجد إشعارات جديدة',
                            ),
                          )
                        : ListView.builder(
                            key: viewport,
                            controller: scrollController,
                            reverse: chat,
                            padding: chat
                                ? const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  )
                                : const EdgeInsets.all(13),
                            itemCount:
                                pending.length +
                                all.length +
                                (more && all.length >= 60 ? 1 : 0),
                            itemBuilder: (_, index) {
                              if (index < pending.length)
                                return Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        pending[index]['args']['message'],
                                        style: font(16),
                                      ),
                                      sub('بانتظار الاتصال', amber),
                                    ],
                                  ),
                                );
                              final i = index - pending.length;
                              return i == all.length
                                  ? button(
                                      busy ? 'جارٍ التحميل…' : 'تحميل الأقدم',
                                      busy ? null : loadOlder,
                                      outline: true,
                                    )
                                  : (chat
                                        ? Builder(
                                            key: ValueKey(
                                              'visible-${all[i]['seq']}',
                                            ),
                                            builder: (ctx) {
                                              visible[all[i]['seq']] = ctx;
                                              return bubble(all[i]);
                                            },
                                          )
                                        : _inboxCard(
                                            c,
                                            s,
                                            all[i],
                                            i == 0 ||
                                                _inboxDay(all[i - 1]) !=
                                                    _inboxDay(all[i]),
                                          ));
                            },
                          ),
                  ),
                  if (chat)
                    room['quiet'] == true
                        ? const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('كتم المدير مشاركتك • للقراءة فقط'),
                          )
                        : composer(),
                ],
              ),
      ),
    );
  }
}

String _inboxDay(RowData e) => stamp(e['created']).substring(0, 10);
Widget _inboxCard(
  BuildContext context,
  Session s,
  RowData e,
  bool newDay, {
  VoidCallback? open,
}) {
  final d = _inboxDay(e);
  final today = baghdad;
  final label = d == today
      ? 'اليوم'
      : d == shift(today, -1)
      ? 'أمس'
      : prettyDay(d);
  final worker = e['worker'] == null ? null : find(s.workers, e['worker']);
  final (glyph, tint) = switch (e['kind']) {
    'attendance' => (Icons.event_available_rounded, teal),
    'request' => (Icons.assignment_ind_outlined, const Color(0xff57529a)),
    'payment' || 'return' => (Icons.account_balance_wallet_outlined, green),
    'profile' => (Icons.person_outline_rounded, amber),
    _ => (Icons.receipt_long_rounded, teal),
  };
  final body = s.hidden ? 'المبالغ مخفية' : '${e['body']}';
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (newDay)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
          child: Row(
            children: [
              Text(label, style: font(15, FontWeight.w700, teal)),
              const SizedBox(width: 12),
              const Expanded(child: Divider()),
              const SizedBox(width: 12),
              sub(isolate(dateDisplay(d))),
            ],
          ),
        ),
      Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: line),
          borderRadius: radius(21),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          enableFeedback: false,
          onTap: clicked(
            open ??
                () => showDialog<void>(
                  context: context,
                  builder: (x) => AlertDialog(
                    title: strong('${e['title']}'),
                    content: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(body),
                          gap,
                          sub(isolate(stamp(e['created']))),
                        ],
                      ),
                    ),
                    actions: [link('إغلاق', () => Navigator.pop(x))],
                  ),
                ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (worker != null)
                  ClipOval(child: workerAvatar(worker, 46))
                else
                  CircleAvatar(
                    radius: 23,
                    backgroundColor: tint.withValues(alpha: .1),
                    child: Icon(glyph, color: tint, size: 23),
                  ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              '${e['title']}',
                              style: font(16, FontWeight.w700),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            isolate(stamp(e['created']).substring(11)),
                            style: font(12, FontWeight.w500, muted),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        body,
                        style: font(
                          14,
                          FontWeight.w500,
                          muted,
                        ).copyWith(height: 1.65),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      small,
    ],
  );
}
