part of 'design_system.dart';

class _VoiceRoom extends StatefulWidget {
  const _VoiceRoom(this.s, this.site, this.staff);
  final Session s;
  final String site;
  final bool staff;
  @override
  State<_VoiceRoom> createState() => _VoiceRoomState();
}

class _VoiceRoomState extends State<_VoiceRoom> with WidgetsBindingObserver {
  String? endpoint;
  int through = 0, connected = 0, seconds = 0;
  bool mute = false, speaker = false, ended = false;
  String status = 'جارٍ الاتصال…';
  Timer? sync, clock;
  List packets = [];
  List<RowData> peers = [];
  Session get s => widget.s;
  bool get current =>
      mounted && !ended && s.active && s.project['id'] == widget.site;
  Future<RowData> api(String mode, [RowData data = const {}]) => s.call({
    'project': widget.site,
    'action': widget.staff ? 'staffCall' : 'chatCall',
    'args': {'mode': mode, 'endpoint': endpoint, ...data},
  });
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    s.addListener(watch);
    WidgetsBinding.instance.addPostFrameCallback((_) => join());
  }

  void watch() {
    if (!current) end('تغيّر الحساب أو المشروع');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused)
      end('انتهت المكالمة عند مغادرة التطبيق');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    s.removeListener(watch);
    release();
    super.dispose();
  }

  void release() {
    if (ended) return;
    ended = true;
    sync?.cancel();
    clock?.cancel();
    unawaited(runtime.invokeMethod<void>('callEnd').catchError((_) {}));
    if (endpoint != null && s.active)
      unawaited(api('leave').then<void>((_) {}).catchError((_) {}));
  }

  void end(String msg) {
    if (ended) return;
    release();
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
      await runtime.invokeMethod('callPermission');
      if (!current) return;
      final reply = await api('join');
      endpoint = reply['endpoint'];
      if (!current) {
        if (endpoint != null && s.active) await api('leave');
        return;
      }
      await runtime.invokeMethod('callStart', reply);
      if (!current) return;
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
    final r = await runtime.invokeMapMethod<String, dynamic>('callSync', reply);
    if (!current) return;
    for (final msg in rows(reply['incoming'])) {
      through = msg['seq'];
    }
    setState(() {
      packets = r!['packets'];
      connected = r['connected'];
      peers = rows(reply['peers']);
      status = peers.isEmpty
          ? 'بانتظار انضمام الآخرين'
          : connected == 0
          ? 'جارٍ ربط الصوت…'
          : 'متصل صوتيًا مع $connected';
    });
    sync = Timer(
      Duration(
        milliseconds: packets.isNotEmpty
            ? 280
            : connected < peers.length
            ? 900
            : 2300,
      ),
      tick,
    );
  }

  Future<void> tick() async {
    if (!current) return;
    try {
      final r = await api('sync', {
        'muted': mute,
        'through': through,
        'packets': packets,
      });
      if (current) await apply(r);
    } catch (e) {
      end(e is String ? e : 'تعذّر ربط الصوت. جرّب شبكة أخرى وأعد الانضمام');
    }
  }

  Future<void> control(bool mic) async {
    setState(() {
      if (mic) {
        mute = !mute;
      } else {
        speaker = !speaker;
      }
    });
    try {
      await runtime.invokeMethod('callControl', {
        'mute': mute,
        'speaker': speaker,
      });
    } catch (_) {
      end('تعذّر تغيير إعداد الصوت');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xff103940),
    body: SafeArea(
      child: Column(
        children: [
          const SizedBox(height: 38),
          Text(
            widget.staff ? 'اتصال المشرفين' : 'اتصال المشروع',
            style: font(23, FontWeight.w700, Colors.white),
          ),
          small,
          Text(
            s.project['name'] ?? '',
            style: font(15, FontWeight.w500, Colors.white70),
          ),
          gap,
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 53,
                      backgroundColor: const Color(0xff22595b),
                      child: Icon(
                        ended
                            ? Icons.call_end_rounded
                            : Icons.graphic_eq_rounded,
                        size: 53,
                        color: const Color(0xff86e2d0),
                      ),
                    ),
                    gap,
                    Text(
                      status,
                      textAlign: TextAlign.center,
                      style: font(17, FontWeight.w600, Colors.white),
                    ),
                    if (!ended && endpoint != null) ...[
                      small,
                      Text(
                        '${peers.length + 1} مشارك  •  ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
                        style: font(14, FontWeight.w500, Colors.white70),
                      ),
                      gap,
                      for (final p in peers)
                        if (p['name'] != null)
                          Text(
                            '${p["name"]}${p["muted"] == true ? " • مكتوم" : ""}',
                            style: font(16, FontWeight.w500, Colors.white),
                          ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              if (!ended && endpoint != null)
                IconButton.filled(
                  tooltip: mute ? 'فتح الميكروفون' : 'كتم',
                  onPressed: () => control(true),
                  icon: Icon(mute ? Icons.mic_off : Icons.mic),
                  iconSize: 28,
                ),
              IconButton.filled(
                tooltip: ended ? 'عودة' : 'مغادرة',
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xffd74652),
                  padding: const EdgeInsets.all(19),
                ),
                onPressed: () {
                  release();
                  Navigator.pop(context);
                },
                icon: Icon(
                  ended ? Icons.arrow_forward : Icons.call_end_rounded,
                ),
                iconSize: 32,
              ),
              if (!ended && endpoint != null)
                IconButton.filled(
                  tooltip: 'مكبر الصوت',
                  onPressed: () => control(false),
                  icon: Icon(speaker ? Icons.volume_up : Icons.hearing),
                  iconSize: 28,
                ),
            ],
          ),
          const SizedBox(height: 48),
        ],
      ),
    ),
  );
}
