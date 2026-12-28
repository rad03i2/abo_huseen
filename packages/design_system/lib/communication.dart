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
              icon: Transform.rotate(
                angle: -.67,
                child: const Icon(
                  Icons.send_rounded,
                  textDirection: TextDirection.ltr,
                ),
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
void openCommunication(BuildContext c, Session s, bool chat) {
  if (demo) {
    message(c, 'هذه الميزة متاحة في النسخة السحابية');
    return;
  }
  Navigator.push(
    c,
    MaterialPageRoute(
      builder: (_) =>
          _Communication(s, chat, s.project['id']?.toString() ?? ''),
    ),
  );
}

class _Communication extends StatefulWidget {
  const _Communication(this.s, this.chat, this.project);
  final Session s;
  final bool chat;
  final String project;
  @override
  State<_Communication> createState() => _CommunicationState();
}

class _CommunicationState extends State<_Communication> {
  final text = TextEditingController();
  final scrollController = ScrollController();
  final older = <RowData>[];
  bool busy = false, loading = true, marking = false, more = true;
  String? error, pendingKey, pendingText;
  int marked = 0;
  Session get s => widget.s;
  bool get chat => widget.chat;
  bool get valid => s.active && s.project['id'] == widget.project;
  String get listKey => chat ? 'messages' : 'notices';
  List<RowData> get items {
    final by = <int, RowData>{};
    for (final e in [...older, ...rows(s.communication[listKey])]) {
      if ((chat || e['kind'] != 'chat') && e['seq'] is num)
        by[(e['seq'] as num).toInt()] = e;
    }
    return by.values.toList()
      ..sort((a, b) => (b['seq'] as num).compareTo(a['seq'] as num));
  }

  @override
  void initState() {
    super.initState();
    s.addListener(changed);
    loading = items.isEmpty;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !valid) return;
      await mark();
      if (mounted && valid) await load();
    });
  }

  @override
  void dispose() {
    s.removeListener(changed);
    text.dispose();
    scrollController.dispose();
    super.dispose();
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
      await s.commAction('comm', projectId: widget.project);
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
    if (!valid || marking || items.isEmpty) return;
    final through = (items.first['seq'] as num).toInt();
    if (through <= marked || (chat ? s.chatUnread : s.unread) == 0) return;
    marked = through;
    marking = true;
    try {
      await s.commAction(
        chat ? 'chatRead' : 'commRead',
        projectId: widget.project,
        args: {'through': through},
      );
    } catch (e) {
      if (mounted && !chat) message(context, 'تعذر تعليم الإشعارات كمقروءة');
    } finally {
      marking = false;
      if (mounted) {
        setState(() {});
        if (valid && items.isNotEmpty && items.first['seq'] > marked)
          unawaited(mark());
      }
    }
  }

  Future<void> loadOlder() async {
    if (busy || items.isEmpty) return;
    setState(() => busy = true);
    try {
      final r = await s.commAction(
        'comm',
        projectId: widget.project,
        args: {(chat ? 'beforeMessage' : 'beforeNotice'): items.last['seq']},
      );
      final page = rows(r[listKey]);
      if (mounted)
        setState(() {
          older.addAll(page);
          more = page.length == 60;
        });
    } catch (e) {
      if (mounted) message(context, 'تعذر تحميل السابق');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> send() async {
    final msg = text.text.trim();
    if (busy || msg.isEmpty || !valid) return;
    if (msg.length > 2000) {
      message(context, 'الرسالة طويلة جداً');
      return;
    }
    if (pendingText != msg) {
      pendingText = msg;
      pendingKey = operationId();
    }
    setState(() => busy = true);
    try {
      await s.commAction(
        'chatSend',
        projectId: widget.project,
        args: {'message': msg, 'key': pendingKey},
      );
      if (!mounted) return;
      text.clear();
      pendingKey = null;
      pendingText = null;
      if (scrollController.hasClients)
        scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      unawaited(mark());
    } catch (e) {
      if (mounted)
        message(context, e is String ? e : 'تعذر الإرسال • حاول مرة أخرى');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget avatar(RowData e) =>
      s.communication['photos']?[e['portraitKey']] != null
      ? profilePhoto(s.communication['photos'][e['portraitKey']], 43)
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
  Widget bubble(RowData e) {
    final mine = e['mine'] == true;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        textDirection: mine ? TextDirection.ltr : TextDirection.rtl,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          avatar(e),
          const SizedBox(width: 9),
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 460),
              padding: const EdgeInsets.fromLTRB(13, 9, 13, 10),
              decoration: BoxDecoration(
                color: mine ? const Color(0xffe2f4ef) : Colors.white,
                borderRadius: radius(18),
                border: Border.all(color: line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${e['name'] ?? ''}${mine ? ' (أنت)' : ''}',
                        style: font(14, FontWeight.w700, teal),
                      ),
                      if (e['manager'] == true)
                        badge(e['supervisor'] == true ? 'مشرف' : 'المدير'),
                    ],
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    '${e['message'] ?? ''}',
                    style: font(16, FontWeight.w500),
                  ),
                  const SizedBox(height: 5),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: sub(stamp('${e['created']}')),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    final pending = chat
        ? s.pendingWork.reversed
              .where(
                (q) =>
                    q['project'] == widget.project && q['action'] == 'chatSend',
              )
              .toList()
        : <RowData>[];
    final all = items;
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
            Text(chat ? 'مجموعة المشروع' : 'الإشعارات'),
            Text(
              '${s.project['name'] ?? ''}${chat ? ' • ${s.communication['memberCount'] ?? 0} أعضاء' : ''}',
              style: font(12, FontWeight.w500, muted),
            ),
          ],
        ),
        actions: [
          if (!chat && valid) link('سجل الحركات', () => openReceipts(c, s)),
          if (chat)
            iconButton('تحديث', Icons.refresh_rounded, () => unawaited(load())),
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
                            controller: scrollController,
                            reverse: chat,
                            padding: const EdgeInsets.all(13),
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
                                        ? bubble(all[i])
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
                    Material(
                      color: Colors.white,
                      elevation: 3,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: TextField(
                                controller: text,
                                minLines: 1,
                                maxLines: 4,
                                maxLength: 2000,
                                enabled: !busy,
                                decoration: InputDecoration(
                                  hintText: 'اكتب رسالة للفريق…',
                                  counterText: '',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filled(
                              tooltip: 'إرسال الرسالة',
                              style: IconButton.styleFrom(
                                backgroundColor: teal,
                                enableFeedback: false,
                              ),
                              onPressed: busy ? null : clicked(send),
                              icon: busy
                                  ? const SizedBox.square(
                                      dimension: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Transform.rotate(
                                      angle: -.67,
                                      child: const Icon(
                                        Icons.send_rounded,
                                        textDirection: TextDirection.ltr,
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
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
