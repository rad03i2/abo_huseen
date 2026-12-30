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
  const _Communication(
    this.s,
    this.chat,
    this.project,
    this.staff, {
    this.inMeeting = false,
    this.notice,
  });
  final bool inMeeting;
  final int? notice;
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
  bool revoked = false;
  bool retryRead = false;
  void rememberDraft() {
    if (!valid || !chat) return;
    final value = text.text;
    unawaited(
      s.storeRoomDraft(
        roomKey,
        value.isEmpty
            ? null
            : {
                'text': value,
                'offset': text.selection.extentOffset,
                'reply': reply?['seq'],
                if (pendingText != null &&
                    photo == null &&
                    recording == null &&
                    pendingText!.length < 6000)
                  'signature': pendingText,
                'key': pendingKey,
              },
      ),
    );
  }

  void paintAudio(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  bool get valid =>
      s.active &&
      !revoked &&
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
      final old = s.roomDraft(roomKey);
      if (old != null) {
        text.text = old['text'];
        text.selection = TextSelection.collapsed(
          offset: (old['offset'] as int).clamp(0, text.text.length),
        );
        pendingText = old['signature'];
        pendingKey = old['key'];
        reply = items
            .where((v) => v['seq'] == old['reply'] && v['removed'] != true)
            .firstOrNull;
      }
      scrollController.addListener(scheduleMark);
      scrollController.addListener(nearEnd);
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
      final target = widget.notice;
      if (target != null &&
          target > 0 &&
          mounted &&
          valid &&
          room['tools'] == true)
        await archive(source: target);
    });
  }

  @override
  void dispose() {
    if (chat) {
      rememberDraft();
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
    meter?.cancel();
    amplitudes.dispose();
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
      if (!mounted || !valid) return;
      if (room['quiet'] == true && capturing) await finish(false);
      for (final msg in rows(room['messages'])) {
        if (msg['removed'] == true || msg['hidden'] == true) {
          media.remove(msg['seq']);
          local.remove(msg['seq']);
          if (reply?['seq'] == msg['seq']) reply = null;
          if (playing == msg['seq']) await listen(playing!, Uint8List(0));
        }
      }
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
          if (chat &&
              e is String &&
              (e.contains('لا صلاحية') || e.contains('مؤرشف'))) {
            revoked = true;
            media.clear();
            gallery.clear();
            older.clear();
            local.clear();
            text.clear();
            if (!widget.staff) s.communication = {};
            unawaited(s.storeRoomDraft(roomKey, null));
            visibleRoom(false);
            player?.cancel();
            unawaited(
              runtime.invokeMethod<void>('stopVoice').catchError((_) {}),
            );
          }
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

  String emojiQuery = '';
  bool showLatest = false, pausedAudio = false;
  double speed = 1;
  void nearEnd() {
    final next = scrollController.hasClients && scrollController.offset > 360;
    if (next != showLatest && mounted) setState(() => showLatest = next);
  }

  void latest() {
    if (scrollController.hasClients)
      scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
  }

  final focus = FocusNode();
  final tags = <String>{};
  final tagKeys = <String, String>{};
  List<RowData> candidates = [];
  bool sendingAll = false;
  int draftVersion = 0;
  bool tagged(String message, String name) => RegExp(
    '@' + RegExp.escape(name) + r'(?![\p{L}\p{N}_])',
    unicode: true,
  ).hasMatch(message);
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
      extra('Typing', {
        'active': on,
        'recording': capturing,
      }).then<void>((_) {}).catchError((_) {}),
    );
  }

  void query(String value) {
    draftVersion++;
    tags.removeWhere((n) => !tagged(value, n));
    tagKeys.removeWhere((n, k) => !tags.contains(n));
    rememberDraft();
    typing(value.trim().isNotEmpty);
    searchTimer?.cancel();
    setState(() {
      suggestions = [];
      candidates = [];
    });
    final token = RegExp(
      r'(?:^|\s)@([^@\s]{0,40})$',
    ).firstMatch(value)?.group(1);
    if (token == null) return;
    searchTimer = Timer(const Duration(milliseconds: 260), () async {
      try {
        final result = await extra('Names', {'prefix': token, 'scoped': true});
        if (mounted && valid && text.text == value)
          setState(() {
            candidates = rows(result['choices']);
            suggestions = candidates.isNotEmpty
                ? candidates.map((e) => e['name'] as String).toList()
                : List<String>.from(result['names']);
            if (room['admin'] == true && 'الجميع'.startsWith(token))
              suggestions.add('الجميع');
          });
      } catch (_) {}
    });
  }

  void mention(String name, [String? key]) {
    if (tags.length >= 12 && !tags.contains(name)) {
      message(context, 'يمكنك الإشارة إلى ١٢ شخصاً فقط');
      return;
    }
    if (key != null && tagKeys[name] != null && tagKeys[name] != key) {
      message(context, 'اختر شخصاً واحداً بهذا الاسم لكل رسالة');
      return;
    }
    final next = text.text.substring(0, text.text.lastIndexOf('@')) + '@$name ';
    if (next.length > 2000) return;
    text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    setState(() {
      suggestions = [];
      if (name != 'الجميع') tags.add(name);
      if (key != null) tagKeys[name] = key;
    });
    query(next);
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
    if (msg.length > 2000) {
      message(context, 'النص يتجاوز ٢٠٠٠ وحدة، اختصره أولاً');
      return;
    }
    if (sendingAll) return;
    final version = draftVersion;
    final original = text.text;
    final names = tags.where((n) => tagged(msg, n)).take(12).toList();
    final all =
        room['admin'] == true &&
        RegExp(r'(?:^|\s)@الجميع(?:$|\s)').hasMatch(msg);
    final count = (room['memberCount'] ?? 1) - 1;
    if (all) {
      sendingAll = true;
      try {
        if (!await confirm(
              context,
              'تنبيه الجميع؟',
              'ستصل إشارة إلى $count من أعضاء المجموعة.',
              ok: 'إرسال',
            ) ||
            !mounted ||
            !valid ||
            draftVersion != version)
          return;
      } finally {
        sendingAll = false;
      }
    }
    final priorReply = reply;
    final payload = <String, dynamic>{
      'message': msg,
      if (reply != null) 'reply': reply!['seq'],
      if (names.isNotEmpty) 'mentions': names,
      if (names.isNotEmpty && names.every(tagKeys.containsKey))
        'targets': [
          for (final n in names) {'key': tagKeys[n], 'at': msg.indexOf('@$n')},
        ],
      if (all) ...{'everyone': true, 'recipients': count},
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
      if (photo == null && recording == null)
        await s.storeRoomDraft(roomKey, {
          'text': original,
          'offset': text.selection.extentOffset,
          'reply': priorReply?['seq'],
          'signature': signature,
          'key': pendingKey,
        }, durable: true);
      if (!mounted || !valid) return;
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
      if (text.text == original && version == draftVersion) text.clear();
      setState(() {
        if (identical(reply, priorReply)) reply = null;
        photo = null;
        recording = null;
        pendingKey = null;
        pendingText = null;
        if (text.text.isEmpty) {
          suggestions = [];
          tags.clear();
          tagKeys.clear();
        }
      });
      rememberDraft();
      if (res['queued'] == true)
        message(context, 'ستُرسل الرسالة عند عودة الاتصال');
      if (scrollController.hasClients && !showLatest)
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
    final source = await options('إرفاق صورة', {
      'gallery': 'صور الجهاز',
      if (!widget.inMeeting) 'camera': 'التقاط صورة بالكاميرا',
    });
    if (!mounted || !valid || source == null || busy) return;
    setState(() => busy = true);
    try {
      final bytes = await runtime.invokeMethod<String>('chatPhoto', source);
      if (mounted && valid && bytes != null) setState(() => photo = bytes);
    } catch (_) {
      if (mounted) message(context, 'تعذّر إرفاق الصورة');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> rotatePhoto() async {
    if (busy || photo == null) return;
    setState(() => busy = true);
    try {
      final result = await runtime.invokeMethod<String>('rotatePhoto', photo);
      if (mounted && valid && result != null) setState(() => photo = result);
    } catch (_) {
      if (mounted) message(context, 'تعذر تدوير الصورة');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Timer? meter;
  bool hold = false, lockedRecording = false, openingRecorder = false;
  bool? released;
  Offset? startPoint;
  int? pointer;
  final amplitudes = ValueNotifier<List<double>>([]);
  void endHold(bool keep) {
    if (!hold) return;
    hold = false;
    if (openingRecorder) {
      released = keep;
      return;
    }
    if (capturing) unawaited(finish(keep));
  }

  Widget recordingButton() {
    if (busy || widget.inMeeting)
      return const IconButton.filled(
        onPressed: null,
        icon: Icon(Icons.mic_rounded),
      );
    return Listener(
      onPointerDown: (e) {
        pointer = e.pointer;
        startPoint = e.position;
      },
      child: GestureDetector(
        onLongPress: () {
          if (busy || widget.inMeeting || capturing) return;
          hold = true;
          unawaited(startRecording());
        },
        child: Tooltip(
          message: 'تسجيل صوتي',
          triggerMode: TooltipTriggerMode.manual,
          child: IconButton.filled(
            onPressed: startRecording,
            icon: const Icon(Icons.mic_rounded),
          ),
        ),
      ),
    );
  }

  Widget recordingGestures() => Listener(
    onPointerUp: (e) {
      if (e.pointer == pointer) endHold(true);
    },
    onPointerCancel: (e) {
      if (e.pointer == pointer) endHold(false);
    },
    onPointerMove: (e) {
      if (!hold || pointer != e.pointer || startPoint == null) return;
      final shift = e.position - startPoint!;
      if (shift.dx.abs() > 72)
        endHold(false);
      else if (shift.dy < -54) {
        setState(() {
          hold = false;
          lockedRecording = true;
        });
      }
    },
    child: composer(),
  );
  Future<void> startRecording() async {
    if (busy || capturing || widget.inMeeting) return;
    openingRecorder = true;
    released = null;
    lockedRecording = false;
    setState(() => busy = true);
    try {
      await runtime.invokeMethod('recordVoice');
      if (!mounted ||
          !valid ||
          room['quiet'] == true ||
          released != null ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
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
      lastKey = null;
      typing(true);
      amplitudes.value = [];
      bool reading = false;
      meter = Timer.periodic(const Duration(milliseconds: 125), (t) async {
        if (reading || !capturing || !mounted) return;
        reading = true;
        try {
          final amp = await runtime.invokeMethod<int>('voiceAmplitude');
          if (mounted && capturing && meter == t && amp != null) {
            final v = amplitudes.value;
            amplitudes.value = [
              ...v.skip(v.length >= 40 ? 1 : 0),
              (amp / 20000).clamp(0.0, 1.0),
            ];
          }
        } catch (_) {
        } finally {
          reading = false;
        }
      });
      timer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return;
        setState(() => seconds++);
        if (seconds % 3 == 0) typing(true);
        if (seconds >= 60) unawaited(finish(true));
      });
    } catch (_) {
      if (mounted) message(context, 'تعذّر التسجيل. تأكد من إذن الميكروفون');
    } finally {
      openingRecorder = false;
      if (!capturing) hold = false;
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> finish(bool keep) async {
    if (!capturing) return;
    timer?.cancel();
    meter?.cancel();
    hold = false;
    typing(false);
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

  Future<void> adjustAudio(String op, num value) async {
    if (playing == null || widget.inMeeting) return;
    try {
      await runtime.invokeMethod('adjustVoice', {'op': op, 'value': value});
      if (!mounted) return;
      setState(() {
        if (op == 'pause') pausedAudio = value == 1;
        if (op == 'speed') speed = value.toDouble();
        if (op == 'seek') position.value = value.toInt();
      });
    } catch (_) {
      if (mounted) message(context, 'تعذّر تغيير التشغيل');
    }
  }

  Future<void> listen(int seq, Uint8List bytes) async {
    if (widget.inMeeting) return;
    final version = ++playbackEpoch;
    player?.cancel();
    position.value = 0;
    pausedAudio = false;
    speed = 1;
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
        if (checkingPosition || pausedAudio) return;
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
        if (!selected && room['tools'] == true) s.effect('reaction');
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
    if (room['quiet'] == true || e['removed'] == true) {
      if (room['tools'] == true) messageActions(e);
      return;
    }
    if (room['tools'] != true) s.effect('reaction');
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Wrap(
              children: [
                for (final symbol in [
                  '👍',
                  '❤️',
                  '😂',
                  '👏',
                  '😮',
                  '😢',
                  if (room['tools'] == true) ...['✅', '👀', '🛠️', '🙏', '⚠️'],
                ])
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
            if (room['tools'] == true)
              ListTile(
                leading: const Icon(Icons.more_horiz),
                title: strong('خيارات الرسالة'),
                onTap: () {
                  Navigator.pop(c);
                  messageActions(e);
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
      return Text(value, style: font(16).copyWith(height: 1.48));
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
      style: font(16).copyWith(height: 1.48),
    );
  }

  bool joining = false;
  Future<void> joinRoom(String? meeting) async {
    if (widget.inMeeting) {
      Navigator.pop(context);
      return;
    }
    if (!valid ||
        busy ||
        joining ||
        capturing ||
        meeting == null && room['canStart'] != true)
      return;
    joining = true;
    try {
      if (meeting == null &&
          !await confirm(
            context,
            'مكالمة صوتية جماعية',
            '${s.project['name']} • ${room['memberCount'] ?? 0} أعضاء. سيرن هاتف أعضاء المجموعة. تبدأ بالصوت فقط، وتستطيع تشغيل الكاميرا لاحقًا. قد تظهر عناوين الشبكة للمشاركين. يستمر الصوت عند الرجوع للدردشة أو فتح تطبيق آخر، وتتوقف الكاميرا.',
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
    if (e['hidden'] == true)
      return TextButton(
        onPressed: () => change(e, 'hide', {'enabled': false}),
        child: const Text('مخفية لديك • إظهار'),
      );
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
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.end,
            children: [
              if (expanded == id)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: sub(isolate(stamp(e['created']))),
                ),
              Row(
                textDirection: mine ? TextDirection.rtl : TextDirection.ltr,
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
                        maxWidth: (MediaQuery.sizeOf(context).width * .82)
                            .clamp(120, 560)
                            .toDouble(),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: mine ? const Color(0xffddf3ef) : Colors.white,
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
                              style: font(14, FontWeight.w700, teal),
                            ),
                          if (e['quote'] != null)
                            GestureDetector(
                              onTap: room['tools'] == true
                                  ? () => messageActions(e['quote'])
                                  : null,
                              child: quote(e['quote']),
                            ),
                          if (e['mediaType'] != null) inlineMedia(e),
                          if (e['mediaType'] == null ||
                              ![
                                '📷 صورة',
                                '🎙 رسالة صوتية',
                              ].contains(e['message']))
                            bodyText(e),
                          if (room['tools'] == true && e['removed'] != true)
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (e['interactive'] == true ||
                                    e['ack'] == true)
                                  TextButton(
                                    onPressed: () => messageActions(e),
                                    child: Text(
                                      e['interactive'] == true
                                          ? 'التفاصيل والمشاركة'
                                          : 'تأكيد الاطلاع',
                                    ),
                                  ),
                                Text(
                                  "${(e['revision'] ?? 1) > 1 ? 'معدّلة • ' : ''}${stamp(e['created']).substring(11, 16)}",
                                  style: font(12, FontWeight.w400, muted),
                                ),
                                IconButton(
                                  tooltip: 'خيارات الرسالة',
                                  icon: const Icon(Icons.more_horiz, size: 18),
                                  onPressed: () => messageActions(e),
                                ),
                              ],
                            ),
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
                  for (final (i, n) in suggestions.indexed)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: ActionChip(
                        avatar:
                            i < candidates.length &&
                                candidates[i]['photo'] != null
                            ? profilePhoto(candidates[i]['photo'], 26)
                            : null,
                        label: Text(
                          i < candidates.length &&
                                  candidates[i]['disambiguate'] != null
                              ? '@$n • ${candidates[i]['disambiguate']} ${i + 1}'
                              : '@$n',
                        ),
                        onPressed: () => mention(
                          n,
                          i < candidates.length ? candidates[i]['key'] : null,
                        ),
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
                Icon(lockedRecording ? Icons.lock : Icons.mic, color: red),
                const SizedBox(width: 6),
                Text(_timeCode(seconds * 1000)),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ValueListenableBuilder<List<double>>(
                        valueListenable: amplitudes,
                        builder: (_, v, _) => CustomPaint(
                          size: const Size(double.infinity, 26),
                          painter: _WavePainter(v, 0),
                        ),
                      ),
                      if (hold)
                        Text(
                          'ارفع للتثبيت، اسحب جانباً للإلغاء',
                          style: font(11),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'إنهاء التسجيل',
                  onPressed: () => finish(true),
                  icon: const Icon(Icons.stop_circle, color: teal),
                ),
              ],
            )
          else ...[
            if (photo != null || recording != null)
              Row(
                children: [
                  if (photo != null)
                    IconButton(
                      tooltip: 'تدوير الصورة',
                      icon: const Icon(Icons.rotate_right),
                      onPressed: busy ? null : rotatePhoto,
                    ),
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
                    onPressed: busy
                        ? null
                        : () {
                            if (playing == -1)
                              unawaited(
                                runtime.invokeMethod<void>('stopVoice'),
                              );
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
                IconButton(
                  tooltip: 'رموز وعبارات',
                  onPressed: emojis,
                  icon: const Icon(Icons.emoji_emotions_outlined, color: teal),
                ),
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
                    maxLines: MediaQuery.sizeOf(context).height < 500 ? 2 : 5,
                    textInputAction: TextInputAction.newline,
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
                      counterText: text.text.length >= 1750
                          ? '${text.text.length}/2000'
                          : '',
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                if (text.text.trim().isEmpty &&
                    recording == null &&
                    photo == null)
                  recordingButton()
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
      floatingActionButton: chat && showLatest
          ? FloatingActionButton.small(
              heroTag: null,
              tooltip: 'أحدث الرسائل',
              onPressed: latest,
              child: const Icon(Icons.keyboard_arrow_down_rounded),
            )
          : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.endTop,
      appBar: AppBar(
        titleSpacing: 2,
        toolbarHeight:
            (chat ? 76.0 : 56.0) +
            (MediaQuery.textScalerOf(c).scale(30) - 30).clamp(0, 80),
        leading: iconButton(
          'رجوع',
          FluentIcons.arrow_right_24_regular,
          () => Navigator.pop(c),
        ),
        title: GestureDetector(
          onTap: chat ? info : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.staff
                    ? 'مجموعة المشرفين'
                    : chat
                    ? s.project['name'] ?? 'مجموعة المشروع'
                    : 'الإشعارات',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: font(18, FontWeight.w700),
              ),
              Text(
                chat &&
                        room['recording'] is List &&
                        (room['recording'] as List).isNotEmpty
                    ? "${room['recording'].first} يسجّل صوتاً…"
                    : chat &&
                          room['typing'] is List &&
                          (room['typing'] as List).isNotEmpty
                    ? "${(room['typing'] as List).take(2).join('، ')} يكتب…"
                    : chat
                    ? s.offline
                          ? 'بانتظار الإنترنت'
                          : '${room['memberCount'] ?? 0} أعضاء'
                    : s.project['name'] ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: font(12, FontWeight.w500, muted),
              ),
            ],
          ),
        ),
        actions: [
          if (chat &&
              room['tools'] == true &&
              MediaQuery.sizeOf(c).width >= 390)
            IconButton(
              tooltip: 'بحث',
              onPressed: searchArchive,
              icon: const Icon(Icons.search),
            ),
          if (chat)
            IconButton(
              tooltip: 'معلومات المجموعة',
              onPressed: info,
              icon: const Icon(Icons.more_vert),
            ),
          if (!chat && valid) link('سجل الحركات', () => openReceipts(c, s)),
          if (chat &&
              room['members'] != null &&
              MediaQuery.sizeOf(c).width >= 360)
            IconButton(
              tooltip: 'الأعضاء',
              onPressed: members,
              icon: const Icon(Icons.people_outline_rounded),
            ),
          if (chat && (room['canStart'] == true || room['callActive'] == true))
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
                  if (chat &&
                      rows(room['pins']).isNotEmpty &&
                      MediaQuery.viewInsetsOf(c).bottom == 0)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.push_pin_rounded, color: teal),
                      title: Text(
                        room['pins'][0]['message'],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        "${room['pins'][0]['name']} • ${room['pins'].length} مثبّت",
                        maxLines: 1,
                      ),
                      onTap: () => messageActions(room['pins'][0]),
                      trailing: IconButton(
                        icon: const Icon(Icons.list),
                        onPressed: () => archive(filter: 'pinned'),
                      ),
                    ),
                  if (chat && widget.inMeeting)
                    TextButton.icon(
                      onPressed: () => Navigator.pop(c),
                      icon: const Icon(Icons.phone_in_talk),
                      label: const Text('العودة للمكالمة'),
                    ),
                  if (chat &&
                      !widget.inMeeting &&
                      room['meeting'] != null &&
                      room['participants'] != null)
                    ColoredBox(
                      color: const Color(0xffd9f5ec),
                      child: ListTile(
                        dense: true,
                        leading: const Icon(Icons.graphic_eq, color: teal),
                        title: Text(
                          "مكالمة جارية • ${room['participants']}/8",
                          style: font(14, FontWeight.w700),
                        ),
                        trailing: TextButton(
                          onPressed: room['participants'] >= 8
                              ? null
                              : () => joinRoom(room['meeting']),
                          child: Text(
                            room['participants'] >= 8 ? 'مكتملة' : 'انضمام',
                          ),
                        ),
                      ),
                    ),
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
                                              final e = all[i],
                                                  day = _inboxDay(e);
                                              return Column(
                                                children: [
                                                  if (i == all.length - 1 ||
                                                      _inboxDay(all[i + 1]) !=
                                                          day)
                                                    Padding(
                                                      padding:
                                                          const EdgeInsets.all(
                                                            7,
                                                          ),
                                                      child: sub(
                                                        day == baghdad
                                                            ? 'اليوم'
                                                            : dt(baghdad)
                                                                      .difference(
                                                                        dt(day),
                                                                      )
                                                                      .inDays ==
                                                                  1
                                                            ? 'أمس'
                                                            : dateDisplay(day),
                                                      ),
                                                    ),
                                                  if (i > 0 &&
                                                      i + 1 ==
                                                          room['chatUnread'])
                                                    sub(
                                                      'رسائل غير مقروءة',
                                                      teal,
                                                    ),
                                                  if (i + 1 < all.length &&
                                                      e['portraitKey'] !=
                                                          all[i +
                                                              1]['portraitKey'])
                                                    small,
                                                  bubble(e),
                                                ],
                                              );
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
                        : recordingGestures(),
                ],
              ),
      ),
    );
  }
}

String _inboxDay(RowData e) =>
    e['created'] == null ? baghdad : stamp(e['created']).substring(0, 10);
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
