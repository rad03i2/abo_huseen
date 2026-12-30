part of 'design_system.dart';

String _dialNumber(String raw) {
  final digits = raw
      .replaceAll(RegExp(r'[\s()\-\u200e\u200f\u2066-\u2069]'), '')
      .replaceAllMapped(
        RegExp('[٠-٩۰-۹]'),
        (m) => (m[0]!.codeUnitAt(0) % 16).toString(),
      );
  return RegExp(r'^\+?[0-9]{3,18}$').hasMatch(digits) ? digits : '';
}

class WorkerContact extends StatefulWidget {
  const WorkerContact(this.s, this.worker, {super.key});
  final Session s;
  final RowData worker;
  @override
  State<WorkerContact> createState() => _WorkerContactState();
}

class _WorkerContactState extends State<WorkerContact> {
  int? waiting;
  Future<void> contact(int which) async {
    if (waiting != null) return;
    final s = widget.s,
        w = widget.worker,
        project = s.project['id'],
        epoch = s.generation;
    bool safe() =>
        mounted &&
        s.active &&
        !s.locked &&
        s.generation == epoch &&
        s.project['id'] == project &&
        widget.worker['id'] == w['id'];
    if (!safe()) return;
    waiting = which;
    try {
      if (which == 2) {
        final phone = _dialNumber(w['phone']?.toString() ?? '');
        if (phone.isEmpty) throw 'أضف رقم هاتف صحيحاً في إعدادات العامل';
        await runtime.invokeMethod('phoneDial', phone);
        return;
      }
      if (demo) throw 'التواصل الخاص متاح في النسخة السحابية';
      if (which == 0 && !await _confirmDirect(context, w['name'])) return;
      if (!safe()) return;
      setState(() => waiting = which);
      final info = await s.call({
        'action': 'directOpen',
        'project': project,
        'args': {'worker': w['id']},
      });
      if (!safe() || ModalRoute.of(context)?.isCurrent != true) return;
      final String direct = info['direct'];
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => which == 0
              ? _VoiceRoom(s, project, false, direct: direct)
              : _PrivateChat(s, project, direct),
        ),
      );
      if (safe()) unawaited(s.refreshCommunication());
    } catch (e) {
      if (safe())
        message(
          context,
          e is String
              ? e
              : which == 2
              ? 'تعذّر فتح تطبيق الهاتف'
              : 'تعذّر التواصل مع العامل',
        );
    } finally {
      if (mounted) setState(() => waiting = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget action(int index, IconData icon, String text, Color color) =>
        Expanded(
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: color,
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
            ),
            onPressed: waiting == null ? () => contact(index) : null,
            child: Column(
              children: [
                SizedBox(
                  height: 26,
                  width: 26,
                  child: waiting == index
                      ? const CircularProgressIndicator(strokeWidth: 2)
                      : Icon(icon, size: 24),
                ),
                const SizedBox(height: 5),
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        );
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: radius(18),
        side: const BorderSide(color: line),
      ),
      child: Row(
        children: [
          action(0, Icons.wifi_calling_3_outlined, 'اتصال بالتطبيق', teal),
          action(1, Icons.chat_bubble_outline_rounded, 'رسالة خاصة', teal),
          action(2, Icons.phone_outlined, 'اتصال هاتفي', green),
        ],
      ),
    );
  }
}

Future<bool> _confirmDirect(BuildContext c, String name) => confirm(
  c,
  'اتصال خاص مع $name؟',
  'سيرن هاتفه وحده. يبدأ الاتصال بالصوت، وقد يظهر عنوان الشبكة للطرف الآخر.',
  ok: 'اتصال',
);
void openDirectInbox(BuildContext c, Session s) {
  if (demo) {
    message(c, 'التواصل الخاص متاح في النسخة السحابية');
    return;
  }
  final site = s.project['id'];
  if (site == null) return;
  Navigator.push<void>(
    c,
    MaterialPageRoute(builder: (_) => _PrivateChat(s, site, null)),
  );
}

// A null thread is the current account's inbox. Nothing is put in the shared
// group journal or its offline queue.
class _PrivateChat extends StatefulWidget {
  const _PrivateChat(
    this.s,
    this.project,
    this.direct, {
    this.inMeeting = false,
  });
  final Session s;
  final String project;
  final String? direct;
  final bool inMeeting;
  @override
  State<_PrivateChat> createState() => _PrivateChatState();
}

class _PrivateChatState extends State<_PrivateChat>
    with WidgetsBindingObserver {
  final editor = TextEditingController();
  final scroll = ScrollController();
  Session get s => widget.s;
  bool get inbox => widget.direct == null;
  late final int epoch;
  List<RowData> items = [];
  String? titleText, problem, pendingKey, pendingText, meeting;
  bool loading = true, busy = false, sending = false, more = false;
  int readThrough = 0;
  Timer? timer;
  bool get valid =>
      mounted &&
      s.active &&
      epoch == s.generation &&
      !s.locked &&
      s.project['id'] == widget.project;
  bool get visible =>
      valid &&
      ModalRoute.of(context)?.isCurrent == true &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  @override
  void initState() {
    super.initState();
    epoch = s.generation;
    s.addListener(changed);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
    timer = Timer.periodic(Duration(seconds: inbox ? 5 : 2), (_) => load());
  }

  void changed() {
    if (!valid && mounted) {
      setState(() {
        items = [];
        titleText = null;
        editor.clear();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) load();
  }

  @override
  void dispose() {
    timer?.cancel();
    s.removeListener(changed);
    WidgetsBinding.instance.removeObserver(this);
    editor.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<RowData> request(String action, [RowData args = const {}]) => s.call({
    'action': action,
    'project': widget.project,
    'args': {if (!inbox) 'direct': widget.direct, ...args},
  });
  void merge(RowData data, {bool older = false}) {
    final batch = rows(data['messages']);
    if (older || items.isEmpty) more = batch.length == 50;
    final map = {
      for (final m in [...items, ...batch]) m['seq'] as int: m,
    };
    items = map.values.toList()
      ..sort((a, b) => (b['seq'] as int).compareTo(a['seq']));
    if (!older) {
      titleText = data['name'];
      meeting = data['meeting'];
    }
  }

  Future<void> load({bool older = false}) async {
    if (!visible || busy || sending) return;
    busy = true;
    try {
      final mark =
          !inbox &&
              items.isNotEmpty &&
              (!scroll.hasClients || scroll.offset <= 50)
          ? items.first['seq'] as int
          : 0;
      final data = await request(inbox ? 'directList' : 'directMessages', {
        if (older && items.isNotEmpty) 'before': items.last['seq'],
        if (mark > readThrough) 'through': mark,
      });
      if (!visible || sending) return;
      setState(() {
        if (inbox) {
          items = rows(data['threads']);
        } else {
          merge(data, older: older);
        }
        loading = false;
        problem = null;
      });
      if (mark > readThrough) {
        readThrough = mark;
        unawaited(s.refreshCommunication());
      }
    } catch (e) {
      if (visible)
        setState(() {
          if (e != disconnected) {
            items = [];
            titleText = null;
            meeting = null;
          }
          loading = false;
          problem = e is String ? e : 'تعذّر فتح الرسائل';
        });
    } finally {
      busy = false;
    }
  }

  Future<void> send() async {
    final text = editor.text.trim();
    if (sending || !visible || text.isEmpty) return;
    if (text != pendingText) {
      pendingText = text;
      pendingKey = operationId();
    }
    setState(() => sending = true);
    try {
      final data = await request('directSend', {
        'key': pendingKey,
        'message': text,
      });
      if (!valid) return;
      pendingKey = pendingText = null;
      if (editor.text.trim() == text) editor.clear();
      setState(() {
        merge(data);
        problem = null;
      });
      if (visible) {
        s.effect('sent');
        if (scroll.hasClients) scroll.jumpTo(0);
      }
    } catch (e) {
      if (visible)
        message(context, e is String ? e : 'تعذّر الإرسال، حاول مجددًا');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<void> call() async {
    if (!visible || widget.inMeeting) return;
    final id = meeting;
    if (id == null &&
        (!s.manager || !await _confirmDirect(context, titleText!)))
      return;
    if (!visible) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _VoiceRoom(
          s,
          widget.project,
          false,
          direct: widget.direct,
          meeting: id,
        ),
      ),
    );
    if (mounted) await load();
  }

  Widget thread(RowData t) => ListTile(
    contentPadding: const EdgeInsets.symmetric(vertical: 5, horizontal: 16),
    leading: const CircleAvatar(
      backgroundColor: Color(0xffdaf2ed),
      child: Icon(Icons.person_outline, color: teal),
    ),
    title: Text(
      t['name'],
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: font(16, FontWeight.w700),
    ),
    subtitle: Text(
      '${t["role"]}  •  ${t["message"]}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    trailing: t['unread'] > 0
        ? Badge.count(count: t['unread'], backgroundColor: teal)
        : const Icon(Icons.chevron_left),
    onTap: () async {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => _PrivateChat(s, widget.project, t['direct']),
        ),
      );
      if (mounted) await load();
    },
  );
  Widget bubble(RowData m) {
    final mine = m['mine'] == true;
    final when = DateTime.tryParse(m['created'] ?? '')?.toLocal();
    final isCall = m['meeting'] != null;
    return Align(
      alignment: mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .8,
        ),
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        padding: const EdgeInsets.fromLTRB(13, 8, 13, 6),
        decoration: BoxDecoration(
          color: mine ? const Color(0xffd4f3eb) : Colors.white,
          borderRadius: radius(17),
          border: Border.all(color: line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isCall)
              Icon(
                m['meeting'] == meeting ? Icons.phone_in_talk : Icons.call_end,
                color: teal,
                size: 20,
              ),
            Text(m['message'], style: font(16, FontWeight.w500)),
            if (when != null)
              Text(
                when.toString().substring(0, 16),
                textDirection: TextDirection.ltr,
                style: font(11, FontWeight.w500, muted),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!valid) return const Scaffold();
    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        title: Text(
          inbox
              ? (s.manager ? 'رسائل العمال' : 'رسائل الإدارة')
              : titleText ?? 'رسالة خاصة',
          style: font(18, FontWeight.w700),
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (!inbox &&
              s.manager &&
              titleText != null &&
              !widget.inMeeting &&
              meeting == null)
            IconButton(
              tooltip: 'اتصال بالتطبيق',
              onPressed: call,
              icon: const Icon(Icons.wifi_calling_3_outlined, color: teal),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (!inbox)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.lock_outline, size: 15, color: teal),
                    const SizedBox(width: 4),
                    sub('محادثة خاصة بينكما', teal),
                  ],
                ),
              ),
            if (problem != null)
              TextButton(
                onPressed: load,
                child: Text('$problem • إعادة المحاولة'),
              ),
            if (widget.inMeeting)
              TextButton.icon(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.call),
                label: const Text('العودة للمكالمة'),
              )
            else if (meeting != null)
              FilledButton.icon(
                onPressed: call,
                icon: const Icon(Icons.call),
                label: const Text('انضمام للمكالمة الخاصة'),
              ),
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: sub(
                          inbox
                              ? (s.manager
                                    ? 'ابدأ محادثة من ملف العامل'
                                    : 'ستظهر رسائل المدير والمشرفين هنا')
                              : 'اكتب أول رسالة',
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: scroll,
                      reverse: !inbox,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: items.length + (more ? 1 : 0),
                      itemBuilder: (_, i) => i >= items.length
                          ? TextButton(
                              onPressed: () => load(older: true),
                              child: const Text('رسائل أقدم'),
                            )
                          : inbox
                          ? thread(items[i])
                          : bubble(items[i]),
                    ),
            ),
            if (!inbox && titleText != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 7, 12, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: editor,
                        minLines: 1,
                        maxLines: 4,
                        maxLength: 2000,
                        decoration: InputDecoration(
                          hintText: 'رسالة خاصة…',
                          counterText: '',
                          fillColor: Colors.white,
                          filled: true,
                          border: OutlineInputBorder(
                            borderRadius: radius(25),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      style: IconButton.styleFrom(
                        backgroundColor: teal,
                        minimumSize: const Size.square(48),
                      ),
                      tooltip: 'إرسال الرسالة',
                      onPressed: sending ? null : send,
                      icon: sending
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : _sendUp,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
