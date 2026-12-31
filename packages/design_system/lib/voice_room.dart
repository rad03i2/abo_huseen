part of 'design_system.dart';

class _VoiceRoom extends StatefulWidget {
  const _VoiceRoom(
    this.s,
    this.site,
    this.staff, {
    this.meeting,
    this.direct,
    this.incoming = false,
  });
  final String? meeting, direct;
  final bool incoming;
  final Session s;
  final String site;
  final bool staff;
  @override
  State<_VoiceRoom> createState() => _VoiceRoomState();
}

class _VoiceRoomState extends State<_VoiceRoom> with WidgetsBindingObserver {
  String? endpoint;
  // An expired/denied invitation must never tear down somebody else's call.
  String? nativeEndpoint;
  int videoRequest = 0;
  bool backgrounded = false;
  late final int epoch;
  bool camera = false, changing = false, manager = false, silenced = false;
  String? name;
  RowData? me, pendingMute;
  Timer? meterClock;
  bool sampling = false;
  final levels = ValueNotifier<Map<String, double>>({});
  final photos = <String, String>{};
  int through = 0, connected = 0, seconds = 0;
  bool mute = false, speaker = true, ended = false;
  bool raised = false, confirming = false;
  int retries = 0;
  String? gesture, pinned;
  final attempt = operationId();
  Future<void> leave() async {
    if (confirming) return;
    confirming = true;
    try {
      if (!ended &&
          (widget.direct == null && manager ||
              widget.direct == null && me?['host'] == true) &&
          !await confirm(
            context,
            'إنهاء المكالمة للجميع؟',
            'سينقطع الصوت والفيديو عن كل المشاركين.',
            ok: 'إنهاء',
          ))
        return;
      if (!mounted) return;
      release();
      Navigator.pop(context);
    } finally {
      confirming = false;
    }
  }

  String status = 'جارٍ الاتصال…';
  Timer? sync, clock;
  List packets = [];
  List<RowData> peers = [];
  Session get s => widget.s;
  bool get current =>
      mounted &&
      !ended &&
      s.active &&
      s.generation == epoch &&
      !s.locked &&
      (widget.incoming || s.project['id'] == widget.site);
  Future<RowData> api(String mode, [RowData data = const {}]) => s.call({
    'project': widget.site,
    'action': widget.direct != null
        ? 'directCall'
        : widget.staff
        ? 'staffCall'
        : 'chatCall',
    'args': {
      'mode': mode,
      if (widget.direct != null) 'direct': widget.direct,
      'endpoint': endpoint,
      if (widget.meeting != null) 'meeting': widget.meeting,
      ...data,
    },
  });
  @override
  void initState() {
    super.initState();
    epoch = s.generation;
    WidgetsBinding.instance.addObserver(this);
    s.addListener(watch);
    WidgetsBinding.instance.addPostFrameCallback((_) => join());
  }

  void watch() {
    if (!current) end('تغيّر الحساب أو المشروع');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) backgrounded = false;
    if (state == AppLifecycleState.paused) {
      videoRequest++;
      backgrounded = true;
    }
    if (state == AppLifecycleState.paused && camera) {
      // Android also closes video in onStop, even if Flutter is suspended.
      setState(() => camera = false);
      unawaited(
        runtime
            .invokeMethod<void>('camera', {
              'endpoint': nativeEndpoint,
              'enabled': false,
            })
            .catchError((_) {}),
      );
    }
  }

  Route<void>? chatRoute;
  Future<void> openChat() async {
    if (!current || confirming || changing || chatRoute != null) return;
    if (widget.site != s.project['id']) {
      // An invitation from another site must not expose its chat.
      await runtime.invokeMethod('minimizeMeeting');
      return;
    }
    if (camera) await toggleVideo();
    if (!current || camera || chatRoute != null) return;
    final route = MaterialPageRoute<void>(
      builder: (_) => widget.direct != null
          ? _PrivateChat(s, widget.site, widget.direct!, inMeeting: true)
          : _Communication(s, true, widget.site, widget.staff, inMeeting: true),
    );
    chatRoute = route;
    try {
      await Navigator.push(context, route);
    } finally {
      chatRoute = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    s.removeListener(watch);
    release();
    levels.dispose();
    super.dispose();
  }

  bool endedByServer = false;
  void release() {
    if (ended) return;
    ended = true;
    sync?.cancel();
    clock?.cancel();
    meterClock?.cancel();
    final owned = nativeEndpoint;
    nativeEndpoint = null;
    videoRequest++;
    if (owned != null)
      unawaited(
        runtime.invokeMethod<void>('callEnd', owned).catchError((_) {}),
      );
    if (me != null)
      s.effect(
        widget.direct != null || manager || me?['host'] == true || endedByServer
            ? 'ended'
            : 'leave',
      );
    if (endpoint != null && s.active && s.generation == epoch)
      unawaited(api('leave').then<void>((_) {}).catchError((_) {}));
  }

  void end(String msg) {
    if (ended) return;
    endedByServer = true;
    release();
    final route = chatRoute;
    if (route != null && route.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && route.isActive) route.navigator?.removeRoute(route);
      });
    }
    if (mounted)
      setState(() {
        status = msg;
        peers = [];
        connected = 0;
      });
  }

  Future<void> join() async {
    if (!current) return;
    try {
      if (widget.meeting != null) {
        final info = await api('inspect');
        if (!current) return;
        if (info['full'] == true) {
          end('اكتمل العدد ٨/٨');
          return;
        }
        if (info['ended'] == true ||
            info['live'] != true ||
            widget.incoming && info['ring'] != true) {
          end('انتهت الدعوة');
          return;
        }
      }
      await runtime.invokeMethod('callPermission');
      if (!current) return;
      Future<RowData> enter() =>
          api(widget.meeting == null ? 'start' : 'join', {
            'key': attempt,
            if (widget.meeting != null) 'intent': 'accept',
            'incoming': widget.incoming,
          });
      RowData reply;
      try {
        reply = await enter();
      } catch (e) {
        if (e != disconnected || !current) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 480));
        if (!current) return;
        reply = await enter();
      }
      if (reply['ended'] == true) {
        end('انتهت المكالمة');
        return;
      }
      endpoint = reply['endpoint'];
      if (!current) {
        if (endpoint != null && s.active && s.generation == epoch)
          await api('leave');
        return;
      }
      if (widget.meeting != null && reply['meeting'] != widget.meeting) {
        end('تغيّرت المكالمة');
        return;
      }
      if (endpoint == null || endpoint!.isEmpty) throw 'تعذّر بدء الصوت';
      // Claim before awaiting. A pop during startup still sends a scoped stop.
      nativeEndpoint = endpoint;
      await runtime.invokeMethod('callStart', {
        'endpoint': endpoint,
        'meeting': reply['meeting'],
        'relay': reply['relay'],
        'self': {'silenced': reply['self']?['silenced'] == true},
      });
      if (!current) return;
      meterClock = Timer.periodic(const Duration(milliseconds: 220), (_) async {
        if (!current ||
            sampling ||
            connected == 0 ||
            chatRoute != null ||
            WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed)
          return;
        sampling = true;
        try {
          final data = await runtime.invokeMapMethod<String, double>(
            'meters',
            nativeEndpoint,
          );
          if (current && data != null) levels.value = data;
        } catch (_) {
        } finally {
          sampling = false;
        }
      });
      clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (current) setState(() => seconds++);
      });
      await apply(reply);
    } catch (e) {
      end(
        e is String
            ? e
            : e is PlatformException && e.code == 'permission'
            ? 'اسمح بالميكروفون للمشاركة'
            : 'تعذّر بدء الصوت',
      );
    }
  }

  Future<void> apply(RowData reply) async {
    if (reply['ended'] == true || reply['endpoint'] != nativeEndpoint) {
      end('انتهت المكالمة');
      return;
    }
    manager = reply['manager'] == true;
    name = reply['site'];
    me = reply['self'];
    silenced = me?['silenced'] == true;
    if (silenced) mute = true;
    final group = [if (me != null) me!, ...rows(reply['peers'])];
    photos.removeWhere((id, _) => !group.any((m) => m['endpoint'] == id));
    for (final m in group) {
      if (m['photo'] is String) photos[m['endpoint']] = m['photo'];
    }
    // Portraits belong to Flutter. The audio engine only needs the roster,
    // moderation flags and signaling data, even during a simultaneous join.
    RowData audioMember(RowData row) => {
      'endpoint': row['endpoint'],
      'name': row['name'],
      'silenced': row['silenced'] == true,
    };
    final r = await runtime.invokeMapMethod<String, dynamic>('callSync', {
      'endpoint': nativeEndpoint,
      'self': me == null ? null : audioMember(me!),
      'peers': rows(reply['peers']).map(audioMember).toList(),
      'incoming': reply['incoming'] ?? [],
      'direct': widget.direct != null,
    });
    if (!current) return;
    final failed = (r?['failed'] as int?) ?? 0;
    if (failed > 0 && widget.direct != null) {
      end('انقطع الاتصال بالطرف الآخر. جرّب الاتصال مجددًا');
      return;
    }
    for (final msg in rows(reply['incoming'])) {
      through = msg['seq'];
    }
    setState(() {
      packets = r!['packets'];
      connected = r['connected'];
      retries = 0;
      peers = rows(reply['peers']);
      status = peers.isEmpty
          ? (widget.direct == null ? 'بانتظار انضمام الآخرين' : 'بانتظار الرد…')
          : failed > 0
          ? 'متصل مع $connected من ${peers.length} • تعذّر ربط $failed'
          : connected == 0
          ? 'جارٍ ربط الصوت…'
          : 'متصل صوتيًا مع $connected من ${peers.length}';
    });
    sync = Timer(
      Duration(
        milliseconds: packets.isNotEmpty
            ? 280
            : connected + failed < peers.length
            ? 900
            : 1150,
      ),
      tick,
    );
  }

  Future<void> tick() async {
    if (!current) return;
    try {
      final change = pendingMute, pulse = gesture;
      final r = await api('sync', {
        if (change != null) 'silence': change,
        'video': camera,
        'hand': raised,
        if (pulse != null) 'gesture': pulse,
        'known': photos.keys.toList(),
        'muted': mute,
        'through': through,
        'packets': packets,
      });
      if (gesture == pulse) gesture = null;
      if (change != null && identical(change, pendingMute)) pendingMute = null;
      if (current) await apply(r);
    } catch (e) {
      if (current && e == 'لا صلاحية لكتم المشارك' && pendingMute != null) {
        // The participant can leave between opening the dialog and the next
        // heartbeat. Drop only that command. Keep the signaling packets.
        pendingMute = null;
        sync = Timer(const Duration(milliseconds: 150), tick);
        return;
      }
      if (current && e == disconnected && retries < 3) {
        setState(() => status = 'جارٍ استعادة الاتصال…');
        sync = Timer(
          Duration(
            milliseconds: (550 << retries++) + DateTime.now().millisecond % 220,
          ),
          tick,
        );
        return;
      }
      end(e is String ? e : 'تعذّر ربط الصوت. جرّب شبكة أخرى وأعد الانضمام');
    }
  }

  Future<void> control(bool mic) async {
    if (!current || (mic && silenced)) return;
    setState(() {
      if (mic) {
        mute = !mute;
      } else {
        speaker = !speaker;
      }
    });
    try {
      await runtime.invokeMethod('callControl', {
        'endpoint': nativeEndpoint,
        'mute': mute,
        'speaker': speaker,
      });
    } catch (_) {
      end('تعذّر تغيير إعداد الصوت');
    }
  }

  Future<void> toggleVideo() async {
    if (!current || changing || backgrounded) return;
    setState(() => changing = true);
    final enable = !camera;
    final request = ++videoRequest;
    try {
      if (enable) await runtime.invokeMethod('videoPermission');
      if (!current || request != videoRequest || backgrounded) return;
      await runtime.invokeMethod('camera', {
        'endpoint': nativeEndpoint,
        'enabled': enable,
      });
      if (current && request == videoRequest && !backgrounded)
        setState(() => camera = enable);
    } catch (_) {
      if (current)
        message(
          context,
          'تعذّر تشغيل الكاميرا. تحقق من الإذن ومن توفر الكاميرا',
        );
    } finally {
      if (mounted) setState(() => changing = false);
    }
  }

  Future<void> silence(RowData person) async {
    if (!manager || !current || pendingMute != null) return;
    final on = person['silenced'] != true;
    final label = on ? 'كتم الميكروفون' : 'السماح بفتح الميكروفون';
    if (!await confirm(context, label, person['name'], ok: label) || !current)
      return;
    setState(
      () => pendingMute = {'endpoint': person['endpoint'], 'enabled': on},
    );
  }

  Widget tile(RowData person) {
    final id = person['endpoint'] as String;
    final own = id == endpoint;
    final show = own ? camera : person['video'] == true;
    final quiet = own
        ? mute
        : person['muted'] == true || person['silenced'] == true;
    final photo = photos[id];
    return ValueListenableBuilder<Map<String, double>>(
      key: ValueKey(id),
      valueListenable: levels,
      builder: (_, samples, child) {
        final level = quiet ? 0.0 : samples[id] ?? 0.0;
        final speaks = level > .022;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            color: const Color(0xff1a4047),
            borderRadius: radius(22),
            border: Border.all(
              color: speaks ? const Color(0xff6bf1c6) : Colors.white12,
              width: 2,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              child!,
              if ((person['hand'] ?? 0) > 0 || person['gesture'] != null)
                Positioned(
                  top: 6,
                  right: 8,
                  child: Text(
                    "${person['gesture'] ?? ''} ${(person['hand'] ?? 0) > 0 ? '✋ ${person['hand']}' : ''}",
                    style: font(17, FontWeight.w700, Colors.white),
                  ),
                ),
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: ColoredBox(
                  color: Colors.black45,
                  child: Padding(
                    padding: const EdgeInsets.all(9),
                    child: Row(
                      children: [
                        if (speaks) ...[
                          for (final h in [9, 18, 13, 7])
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              height: 4 + h * (level * 7).clamp(.1, 1),
                              width: 3,
                              margin: const EdgeInsets.only(left: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xff62efc1),
                                borderRadius: radius(3),
                              ),
                            ),
                        ] else
                          Icon(
                            quiet
                                ? Icons.mic_off_rounded
                                : Icons.mic_none_rounded,
                            size: 17,
                            color: quiet ? Colors.redAccent : Colors.white70,
                          ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            '${person["name"]}${own ? " • أنت" : ""}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: font(13, FontWeight.w600, Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (manager && !own)
                Positioned(
                  left: 2,
                  top: 2,
                  child: IconButton.filled(
                    tooltip: person['silenced'] == true
                        ? 'السماح بفتح الميكروفون'
                        : 'كتم المشارك',
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: pendingMute == null
                        ? () => silence(person)
                        : null,
                    icon: Icon(
                      person['silenced'] == true ? Icons.mic_off : Icons.mic,
                      size: 20,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
      child: show
          ? AndroidView(
              viewType: 'sijil/meeting',
              creationParams: id,
              creationParamsCodec: const StandardMessageCodec(),
            )
          : Center(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 22, 18, 40),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ClipOval(
                    child: photo != null
                        ? profilePhoto(photo, 94)
                        : person['manager'] == true
                        ? art('role_manager', 94)
                        : workerAvatar(person, 94),
                  ),
                ),
              ),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final people = [if (me != null) me!, ...peers];
    final ready = !ended && me != null;
    final host = widget.direct == null && (manager || me?['host'] == true);
    if (pinned != null)
      people.sort(
        (a, b) => a['endpoint'] == pinned
            ? -1
            : b['endpoint'] == pinned
            ? 1
            : 0,
      );
    return PopScope(
      canPop: ended,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(openChat());
      },
      child: Scaffold(
        backgroundColor: const Color(0xff0a262e),
        body: SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 18),
              Text(
                widget.staff
                    ? 'اجتماع المشرفين'
                    : name ??
                          (widget.direct != null
                              ? 'مكالمة خاصة'
                              : 'اجتماع المشروع'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: font(20, FontWeight.w700, Colors.white),
              ),
              small,
              Text(
                ready
                    ? '${people.length} مشارك  •  ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, "0")}'
                    : status,
                textAlign: TextAlign.center,
                style: font(15, FontWeight.w500, Colors.white70),
              ),
              if (ready)
                Padding(
                  padding: const EdgeInsets.all(7),
                  child: Text(
                    silenced ? 'كتم المدير ميكروفونك' : status,
                    style: font(13, FontWeight.w500, const Color(0xff7ee5cb)),
                  ),
                ),
              Expanded(
                child: ready
                    ? LayoutBuilder(
                        builder: (c, box) {
                          final cols = box.maxWidth > 600
                              ? 4
                              : people.length == 1
                              ? 1
                              : 2;
                          final rows = (people.length / cols).ceil();
                          return GridView.builder(
                            padding: const EdgeInsets.all(12),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: cols,
                                  crossAxisSpacing: 9,
                                  mainAxisSpacing: 9,
                                  mainAxisExtent:
                                      ((box.maxHeight - 24 - 9 * (rows - 1)) /
                                              rows)
                                          .clamp(142.0, 460.0),
                                ),
                            itemCount: people.length,
                            itemBuilder: (_, i) => tile(people[i]),
                          );
                        },
                      )
                    : Center(
                        child: Icon(
                          ended
                              ? Icons.call_end_rounded
                              : Icons.phone_in_talk_outlined,
                          size: 60,
                          color: Colors.white60,
                        ),
                      ),
              ),
              if (ready)
                Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: () => setState(() => raised = !raised),
                      icon: Icon(
                        raised ? Icons.back_hand : Icons.back_hand_outlined,
                        color: Colors.white,
                      ),
                      label: Text(
                        raised ? 'إنزال اليد' : 'رفع اليد',
                        style: font(13, FontWeight.w600, Colors.white),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'تفاعل صامت',
                      icon: const Icon(
                        Icons.add_reaction_outlined,
                        color: Colors.white,
                      ),
                      onSelected: (v) => setState(() => gesture = v),
                      itemBuilder: (_) => [
                        for (final v in ['👍', '👏', '❤️', '✅'])
                          PopupMenuItem(value: v, child: Text(v)),
                      ],
                    ),
                    if (widget.site == s.project['id'])
                      IconButton(
                        tooltip: 'المحادثة',
                        icon: const Icon(
                          Icons.chat_outlined,
                          color: Colors.white,
                        ),
                        onPressed: openChat,
                      ),
                    if (people.length > 1)
                      PopupMenuButton<String>(
                        tooltip: 'تثبيت مشارك',
                        icon: const Icon(
                          Icons.push_pin_outlined,
                          color: Colors.white,
                        ),
                        itemBuilder: (_) => [
                          for (final m in people)
                            PopupMenuItem(
                              value: m['endpoint'],
                              child: Text(m['name']),
                            ),
                        ],
                        onSelected: (id) =>
                            setState(() => pinned = pinned == id ? null : id),
                      ),
                  ],
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    if (ready) ...[
                      IconButton.filled(
                        tooltip: mute ? 'فتح الميكروفون' : 'كتم',
                        onPressed: silenced ? null : () => control(true),
                        icon: Icon(mute ? Icons.mic_off : Icons.mic),
                      ),
                      IconButton.filled(
                        tooltip: camera ? 'إيقاف الكاميرا' : 'تشغيل الكاميرا',
                        onPressed: changing ? null : toggleVideo,
                        icon: Icon(
                          camera ? Icons.videocam : Icons.videocam_off,
                        ),
                      ),
                      IconButton.filled(
                        tooltip: speaker
                            ? 'التحويل إلى سماعة الأذن'
                            : 'تشغيل مكبّر الصوت',
                        style: IconButton.styleFrom(
                          backgroundColor: speaker
                              ? const Color(0xff91ecdb)
                              : Colors.white24,
                          foregroundColor: speaker
                              ? const Color(0xff10313b)
                              : Colors.white,
                        ),
                        onPressed: () => control(false),
                        icon: Icon(speaker ? Icons.volume_up : Icons.hearing),
                      ),
                    ],
                    IconButton.filled(
                      tooltip: ended
                          ? 'عودة'
                          : host
                          ? 'إنهاء للجميع'
                          : 'مغادرة',
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xffda4456),
                        padding: const EdgeInsets.all(17),
                      ),
                      onPressed: leave,
                      icon: Icon(
                        ended ? Icons.arrow_forward : Icons.call_end_rounded,
                      ),
                      iconSize: 28,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
