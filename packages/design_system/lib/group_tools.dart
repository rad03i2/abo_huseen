part of 'design_system.dart';

extension _RoomTools on _CommunicationState {
  Future<T?> panel<T>(String title, List<Widget> children) =>
      showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (c) => SafeArea(
          child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
              children: [
                Text(title, style: font(19, FontWeight.bold)),
                small,
                ...children,
              ],
            ),
          ),
        ),
      );
  Future<String?> options(String title, Map<String, String> labels) =>
      panel<String>(title, [
        for (final e in labels.entries)
          Builder(
            builder: (c) => ListTile(
              title: Text(e.value),
              trailing: const Icon(Icons.chevron_left_rounded),
              onTap: () => Navigator.pop(c, e.key),
            ),
          ),
      ]);
  Future<String?> field(
    String label, {
    String initial = '',
    String hint = '',
    bool multi = false,
  }) async {
    final ctrl = TextEditingController(text: initial);
    return panel<String>(label, [
      TextField(
        controller: ctrl,
        autofocus: true,
        minLines: multi ? 3 : 1,
        maxLines: multi ? 6 : 1,
        decoration: InputDecoration(hintText: hint),
      ),
      gap,
      Builder(
        builder: (c) => FilledButton(
          onPressed: () => Navigator.pop(c, ctrl.text.trim()),
          child: const Text('متابعة'),
        ),
      ),
    ]);
  }

  Future<bool> change(RowData e, String task, [RowData args = const {}]) async {
    if (!mounted || !valid) return false;
    try {
      await extra('Tools', {
        'task': task,
        'seq': e['seq'],
        'revision': e['revision'],
        ...args,
      });
      if (!mounted || !valid) return false;
      if (['delete', 'hide', 'edit'].contains(task)) {
        final id = e['seq'];
        media.remove(id);
        local.remove(id);
        older.clear();
        if (playing == id) await listen(id, Uint8List(0));
        if (reply?['seq'] == id) reply = null;
      }
      if (mounted && valid) await load();
      return true;
    } catch (x) {
      if (mounted) message(context, x is String ? x : 'تعذّر الحفظ');
      return false;
    }
  }

  Future<void> messageActions(RowData row) async {
    if (!mounted || !valid) return;
    try {
      final r = await extra('Tools', {'task': 'find', 'seqOnly': row['seq']});
      if (!mounted || !valid) return;
      final e = rows(r['results']).firstOrNull;
      if (e == null) {
        message(context, 'الرسالة غير متاحة');
        return;
      }
      final a = e['activity'] as RowData?;
      final admin = room['admin'] == true, write = room['quiet'] != true;
      final result = await options(
        "${e['name']} • ${stamp(e['created'])}\n${e['message']}",
        {
          if (e['ack'] == true &&
              e['pinned'] == true &&
              e['confirmedByMe'] != true)
            'ack': 'اطّلعت',
          if (e['confirmedByMe'] == true) 'confirmed': 'تم تأكيد اطلاعك',
          if (admin && e['ack'] == true)
            'list': "تأكيدات النسخة ${e['revision']} • ${e['acks']}",
          if (a != null)
            'activity': switch (a['type']) {
              'event' => 'موعد التجمّع',
              'assign' => 'متابعة المهمة',
              _ => 'التصويت والنتائج',
            },
          if (e['mediaType'] != null) 'media': 'عرض المرفق',
          'thread': 'الرسالة والردود',
          if (write) 'reply': 'ردّ على الرسالة',
          'copy': 'نسخ النص',
          'save': e['saved'] == true ? 'إزالة من المحفوظات' : 'احفظ لي',
          'return': 'علّم للعودة',
          if (e['meeting'] == null && write) ...{
            if (e['mine'] == true && a == null) 'edit': 'تعديل خلال ١٥ دقيقة',
            if (admin) ...{
              'pin': e['pinned'] == true
                  ? 'إلغاء التثبيت للجميع'
                  : 'تثبيت توجيه',
              if (a == null) ...{
                'poll': 'تحويل لاستطلاع',
                'event': 'تحديد موعد تجمّع',
                'assign': 'تكليف بمهمة',
              },
            },
            if (e['mine'] == true || admin) 'delete': 'حذف للجميع',
          },
          if (!admin && e['mine'] != true) 'report': 'إبلاغ المدير بشكل خاص',
          'hide': 'إخفاء لديّ',
        },
      );
      if (!mounted || !valid || result == null) return;
      switch (result) {
        case 'confirmed':
          return;
        case 'list':
          await panel('اطّلع على هذه النسخة', [
            for (final n in e['confirmed']) ListTile(title: Text(n)),
          ]);
          return;
        case 'media':
          await panel('المرفق', [inlineMedia(e)]);
          return;
        case 'thread':
          await archive(source: e['seq']);
          return;
        case 'copy':
          await Clipboard.setData(ClipboardData(text: e['message']));
          return;
        case 'reply':
          chooseReply(e);
          return;
        case 'save':
          await change(e, result, {'enabled': e['saved'] != true});
          return;
        case 'edit':
          final value = await field(
            'تعديل الرسالة',
            initial: e['message'],
            multi: true,
          );
          if (value != null && value != e['message'])
            await change(e, result, {'text': value});
          return;
        case 'delete':
        case 'hide':
        case 'report':
          if (await confirm(
            context,
            result == 'delete'
                ? 'حذف للجميع؟'
                : result == 'hide'
                ? 'إخفاء في حسابك؟'
                : 'إبلاغ المدير؟',
            result == 'report'
                ? 'يرى المدير الرسالة المُبلّغ عنها دون اسم المبلّغ.'
                : result == 'hide'
                ? 'تبقى ظاهرة لباقي الفريق.'
                : 'لن يزيل ذلك النسخ المحفوظة خارج التطبيق.',
            ok: 'تأكيد',
          ))
            await change(e, result);
          return;
        case 'pin':
          if (e['pinned'] == true) {
            await change(e, result, {'enabled': false});
            return;
          }
          final duration = await options('مدة التثبيت', {
            '1': 'يوم',
            '7': 'أسبوع',
            '0': 'حتى الإزالة',
          });
          if (duration == null || !mounted) return;
          final ack = await options('تأكيد الاطلاع', {
            'yes': 'اطلب تأكيداً لهذه النسخة',
            'no': 'تثبيت فقط',
          });
          if (ack != null)
            await change(e, result, {
              'days': int.parse(duration),
              'ack': ack == 'yes',
            });
          return;
        case 'assign':
        case 'event':
        case 'poll':
          final args = <String, dynamic>{};
          if (result == 'assign') {
            final selection = await options('مسؤول المهمة', {
              for (final m in rows(room['members'])) m['key']: m['name'],
            });
            if (selection == null) return;
            args['assignee'] = selection;
          }
          if (result == 'poll') {
            final value = await field(
              'كل خيار في سطر • ٢ إلى ٨',
              hint: 'السبت\nالأحد',
              multi: true,
            );
            if (value == null) return;
            args['options'] = value
                .split('\n')
                .map((v) => v.trim())
                .where((v) => v.isNotEmpty)
                .toList();
            final count = await options('التصويت', {
              'one': 'خيار واحد',
              'many': 'عدة خيارات',
            });
            if (count == null) return;
            args['multi'] = count == 'many';
          }
          final h = int.tryParse(
            await field(
                  result == 'poll'
                      ? 'الإغلاق بعد كم ساعة؟'
                      : 'الموعد بعد كم ساعة؟',
                  initial: '24',
                ) ??
                '',
          );
          if (h == null) return;
          args['hours'] = h;
          await change(e, result, args);
          return;
        case 'activity':
          if (a == null) return;
          final until = stamp(
            DateTime.fromMillisecondsSinceEpoch(
              a['until'],
              isUtc: true,
            ).toIso8601String(),
          );
          if (a['type'] == 'assign') {
            final state = await options("الموعد $until • ${e['state']}", {
              if (write && e['assigned'] == true)
                for (final v in ['مطلوب', 'قيد التنفيذ', 'تم']) v: v,
            });
            if (state != null) await change(e, 'task', {'value': state});
            return;
          }
          final selected = (e['selection'] as String? ?? '')
              .split(',')
              .where((v) => v.isNotEmpty)
              .toSet();
          final can = write && e['closed'] != true;
          final sent = await panel<bool>(
            "$until • ${can ? 'يظهر العدد فقط للفريق' : 'النتائج'}",
            [
              StatefulBuilder(
                builder: (c, update) => Column(
                  children: [
                    for (int i = 0; i < a['options'].length; i++)
                      CheckboxListTile(
                        title: Text("${a['options'][i]}  •  ${e['counts'][i]}"),
                        value: selected.contains('$i'),
                        onChanged: !can
                            ? null
                            : (on) => update(() {
                                if (a['multi'] != true) selected.clear();
                                if (on == true) {
                                  selected.add('$i');
                                } else {
                                  selected.remove('$i');
                                }
                              }),
                      ),
                    if (can)
                      FilledButton(
                        onPressed: selected.isEmpty
                            ? null
                            : () => Navigator.pop(c, true),
                        child: const Text('تأكيد اختياري'),
                      ),
                  ],
                ),
              ),
            ],
          );
          if (sent == true)
            await change(e, 'vote', {'choice': selected.join(',')});
          return;
        default:
          await change(e, result);
      }
    } catch (x) {
      if (mounted) message(context, x is String ? x : 'تعذّر تحميل التفاصيل');
    }
  }

  Future<void> archive({
    int? source,
    String filter = 'all',
    String query = '',
  }) async {
    final list = <RowData>[];
    bool more = true;
    while (mounted && valid) {
      try {
        final r = await extra('Tools', {
          'task': 'find',
          'text': query,
          'filter': filter,
          if (source != null) 'source': source,
          if (list.isNotEmpty) 'before': list.last['seq'],
        });
        if (!mounted || !valid) return;
        final batch = rows(r['results']);
        list.addAll(batch);
        more = batch.length == 40;
      } catch (x) {
        if (mounted)
          message(context, x is String ? x : 'يتطلب بحث الأرشيف اتصالاً');
        return;
      }
      final selected = await panel<int>(
        source != null
            ? 'الرسالة والردود'
            : query.isEmpty
            ? 'أرشيف المجموعة'
            : query,
        [
          if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text('لا توجد نتائج'),
            ),
          for (int i = 0; i < list.length; i++)
            Builder(
              builder: (c) => ListTile(
                title: Text(
                  list[i]['message'],
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  "${list[i]['name']} • ${stamp(list[i]['created'])}",
                ),
                onTap: () => Navigator.pop(c, i),
              ),
            ),
          if (more)
            Builder(
              builder: (c) => TextButton(
                onPressed: () => Navigator.pop(c, -1),
                child: const Text('تحميل الأقدم'),
              ),
            ),
        ],
      );
      if (selected == -1) continue;
      if (selected != null) await messageActions(list[selected]);
      return;
    }
  }

  Future<void> info() async {
    final cmd = await options(
      "${s.project['name']} • ${room['memberCount'] ?? 0} أعضاء",
      {
        'audio': 'الأصوات والإشعارات',
        'help': 'دليل المجموعة',
        if (room['members'] != null) 'members': 'الأعضاء',
        if (room['tools'] == true) ...{
          'search': 'بحث في الأرشيف',
          'pinned': 'المثبّتات',
          'saved': 'محفوظاتي',
          'return': 'للعودة لاحقاً',
          'activities': 'الاستطلاعات والمواعيد والمهام',
          'photo': 'الصور',
          'voice': 'التسجيلات',
          'calls': 'المكالمات',
          'links': 'الروابط',
          'mentions': 'إشاراتي',
          if (room['admin'] == true) 'reports': 'البلاغات الخاصة',
        },
      },
    );
    if (!mounted || !valid || cmd == null) return;
    if (cmd == 'members') {
      members();
      return;
    }
    if (cmd == 'audio') {
      await roomPreferences(context, roomKey);
      return;
    }
    if (cmd == 'help') {
      await panel('مجموعة المشروع', [
        const Text(
          'اسحب الرسالة للرد، أو اضغط مطولاً للتفاعل. ابدأ تسجيلاً بالميكروفون وراجعه قبل الإرسال. للمشاركة في اجتماع اضغط انضمام، والكاميرا تبقى مغلقة إلى أن تشغّلها.',
        ),
      ]);
      return;
    }
    if (cmd == 'search') {
      await searchArchive();
      return;
    }
    await archive(filter: cmd);
  }

  Future<void> searchArchive() async {
    final term = await field(
      'البحث في المجموعة',
      hint: 'اسم أو كلمة من الرسالة',
    );
    if (term != null && mounted) await archive(query: term);
  }

  String get roomKey => '${widget.project}:${widget.staff}';
  Future<void> emojis() async {
    final selected = await panel<String>('رمز أو عبارة', [
      StatefulBuilder(
        builder: (c, update) {
          final values = {
            '👍': 'تمام أوكي ok',
            '👏': 'عاشت إيدك',
            '🛠️': 'حديد مطرقة',
            '⚠️': 'تنبيه',
            '❤️': 'قلب',
            '✅': 'تم',
            '😀': 'سعيد',
            '😂': 'ضحك',
            '😢': 'حزن',
            '👀': 'انتبه',
            '🙏': 'شكرا',
            '👷🏽‍♂️': 'عامل',
            '🌧️': 'مطر',
            '🚚': 'سيارة',
            '🇮🇶': 'العراق',
            '☕': 'قهوة',
            '🧱': 'طابوق',
            '👨‍👩‍👧‍👦': 'أسرة',
            '1️⃣': 'واحد',
          };
          return Column(
            children: [
              TextField(
                decoration: const InputDecoration(
                  hintText: 'بحث مثل حديد أو تمام',
                ),
                onChanged: (v) => update(() => emojiQuery = v.trim()),
              ),
              Wrap(
                children: [
                  for (final e in values.entries)
                    if (e.value.contains(emojiQuery) || e.key == emojiQuery)
                      IconButton(
                        tooltip: e.value,
                        onPressed: () => Navigator.pop(c, e.key),
                        icon: Text(e.key, style: const TextStyle(fontSize: 23)),
                      ),
                ],
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final v in [
                    'تم ✅',
                    'بالطريق 🚚',
                    'وصلت المواد 🧱',
                    'أحتاج توضيح 👀',
                    'عاشت إيدك 👏',
                  ])
                    ActionChip(
                      label: Text(v),
                      onPressed: () => Navigator.pop(c, v),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    ]);
    emojiQuery = '';
    if (!mounted || selected == null) return;
    final sel = text.selection;
    final start = sel.isValid ? sel.start : text.text.length;
    final end = sel.isValid ? sel.end : start;
    text.value = TextEditingValue(
      text: text.text.replaceRange(start, end, selected),
      selection: TextSelection.collapsed(offset: start + selected.length),
    );
    query(text.text);
    focus.requestFocus();
  }
}

Future<void> roomPreferences(BuildContext context, String room) async {
  Future<RowData> call([RowData args = const {}]) async =>
      await runtime.invokeMapMethod<String, dynamic>('roomPrefs', {
        'room': room,
        ...args,
      }) ??
      {};
  try {
    var data = await call();
    var connecting = false;
    if (!context.mounted) return;
    const tones = {
      'message': 'رسالة',
      'mention': 'إشارة',
      'in_chat': 'داخل المجموعة',
      'sent': 'إرسال',
      'reaction': 'تفاعل',
      'join': 'انضمام',
      'leave': 'مغادرة',
      'ended': 'إنهاء المكالمة',
      'incoming_call': 'رنين',
    };
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, update) {
          Future<void> shift(String name, dynamic value) async {
            try {
              data = await call({name: value});
              if (c.mounted) update(() {});
            } catch (_) {
              if (c.mounted) message(c, 'تعذّر حفظ الإعداد');
            }
          }

          return SafeArea(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: [
                strong('فحص الإشعارات'),
                for (final pair in {
                  'enabled': 'إذن الإشعارات',
                  'bound': 'ارتباط هذا الجهاز',
                  'channel': 'أولوية قناة الاتصال',
                  'tone': 'صوت القناة',
                  'full': 'السماح بملء الشاشة',
                  'background': 'السماح بالعمل في الخلفية',
                }.entries)
                  ListTile(
                    dense: true,
                    title: Text(pair.value),
                    trailing: Text(
                      data[pair.key] == true ? 'جاهز' : 'راجع الإعدادات',
                    ),
                  ),
                for (final pair in {
                  'registered': 'آخر ربط بالخادم',
                  'received': 'آخر وصول من Firebase',
                  'posted': 'آخر تنبيه اتصال على الهاتف',
                  'sync': 'آخر مزامنة',
                }.entries)
                  if ((data[pair.key] ?? 0) > 0)
                    sub(
                      "${pair.value} • ${stamp(DateTime.fromMillisecondsSinceEpoch(data[pair.key], isUtc: true).toIso8601String())}",
                    ),
                if (data['background'] == false)
                  TextButton(
                    onPressed: () => runtime.invokeMethod('backgroundSettings'),
                    child: const Text('إعدادات البطارية وعمل التطبيق بالخلفية'),
                  ),
                if (data['enabled'] == true)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.sync),
                    onPressed: connecting
                        ? null
                        : () async {
                            update(() => connecting = true);
                            try {
                              final ok = await runtime.invokeMethod<bool>(
                                'reconnectPush',
                              );
                              data = await call();
                              if (c.mounted)
                                message(
                                  c,
                                  ok == true
                                      ? 'تأكد ربط الجهاز بالخادم'
                                      : 'تعذّر الربط. تحقق من الإنترنت وخدمات Google',
                                );
                            } catch (_) {
                              if (c.mounted)
                                message(c, 'تعذّر الربط. حاول لاحقاً');
                            } finally {
                              if (c.mounted) update(() => connecting = false);
                            }
                          },
                    label: Text(
                      connecting
                          ? 'جارٍ ربط الجهاز…'
                          : 'إعادة ربط الجهاز بالإشعارات',
                    ),
                  ),
                TextButton(
                  onPressed: () async {
                    await runtime.invokeMethod('callSettings');
                  },
                  child: const Text('إعدادات المكالمات على الهاتف'),
                ),
                SwitchListTile(
                  title: const Text('رنين المكالمات على هذا الهاتف'),
                  value: data['ring'] == true,
                  onChanged: (v) => shift('ring', v),
                ),
                if (room.isNotEmpty) ...[
                  strong('تنبيهات هذه المجموعة'),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final pair in {
                        'all': 'الكل',
                        'mention': 'الإشارات',
                        'hour': 'كتم ساعة',
                        'mute': 'كتم',
                      }.entries)
                        ChoiceChip(
                          label: Text(pair.value),
                          selected: data['mode'] == pair.key,
                          onSelected: (_) => shift('mode', pair.key),
                        ),
                    ],
                  ),
                  SwitchListTile(
                    title: const Text('هدوء من ١٠ مساءً إلى ٧ صباحاً'),
                    value: data['night'] == true,
                    onChanged: (v) => shift('night', v),
                  ),
                  SwitchListTile(
                    title: const Text('معاينة النص عند فتح القفل'),
                    value: data['preview'] == true,
                    onChanged: (v) => shift('preview', v),
                  ),
                ],
                strong('أصوات المكالمة'),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('نطق اسم المنضم'),
                  subtitle: const Text(
                    'يُقرأ الاسم الكامل بصوت عربي مثبت على جهازك. إذا لم يتوفر، تسمع نغمة الانضمام.',
                  ),
                  value: data['announce'] != false,
                  onChanged: (value) => shift('announce', value),
                ),
                strong('مؤثرات المجموعات على الهاتف'),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final pair in {
                      'current': 'الحالية',
                      'pack': 'سِجلّ',
                      'soft': 'هادئ',
                      'off': 'بلا مؤثرات',
                    }.entries)
                      ChoiceChip(
                        label: Text(pair.value),
                        selected: data['profile'] == pair.key,
                        onSelected: (_) => shift('profile', pair.key),
                      ),
                  ],
                ),
                sub('يتحكم أندرويد بصوت القنوات الموجودة. المعاينة محلية فقط.'),
                Wrap(
                  children: [
                    for (final pair in {...tones, 'stop': 'إيقاف'}.entries)
                      TextButton(
                        onPressed: () =>
                            runtime.invokeMethod('soundPreview', pair.key),
                        child: Text(pair.value),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  } catch (_) {
    if (context.mounted) message(context, 'تعذّر قراءة إعدادات الهاتف');
  } finally {
    await runtime.invokeMethod<void>('soundPreview', 'stop').catchError((_) {});
  }
}
