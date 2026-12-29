part of 'design_system.dart';

extension _ChatPeople on _CommunicationState {
  Widget face(RowData person, double size) => SizedBox.square(
    dimension: size,
    child: ClipOval(child: FittedBox(child: avatar(person))),
  );
  List<RowData> seen(RowData msg, {bool latest = false}) {
    final id = msg['seq'];
    return rows(room['readers'])
        .where(
          (p) =>
              p['key'] != msg['portraitKey'] &&
              (latest
                  ? p['lastSeq'] == id && p['mine'] != true
                  : p['lastSeq'] >= id),
        )
        .toList();
  }

  void peopleSheet(
    String title,
    List<RowData> people, {
    bool grants = false,
    bool manage = false,
  }) {
    final updating = <String>{};
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, refresh) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(child: strong('$title • ${people.length}')),
              if (grants) sub('فعّل زر الاتصال للسماح للعامل ببدء مكالمة'),
              small,
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: people.length,
                  itemBuilder: (_, i) {
                    final m = people[i];
                    final key = m['key'];
                    return ListTile(
                      leading: face(m, 43),
                      title: Text(m['name'], style: font(16, FontWeight.w600)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          sub(
                            m['supervisor'] == true
                                ? 'مشرف'
                                : m['manager'] == true
                                ? 'المدير'
                                : 'عامل',
                          ),
                          if (manage &&
                              s.manager &&
                              s.data['supervisor'] != true &&
                              m['mine'] != true &&
                              key is String)
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.zero,
                              ),
                              icon: Icon(
                                m['quiet'] == true
                                    ? Icons.chat_outlined
                                    : Icons.speaker_notes_off_outlined,
                                size: 16,
                              ),
                              label: Text(
                                m['quiet'] == true
                                    ? 'السماح بالكتابة'
                                    : 'كتم الكتابة',
                                style: font(13),
                              ),
                              onPressed: updating.contains(key)
                                  ? null
                                  : () async {
                                      refresh(() => updating.add(key));
                                      final enabled = m['quiet'] != true;
                                      try {
                                        final duration =
                                            enabled && room['tools'] == true
                                            ? await options('مدة منع الكتابة', {
                                                '60': 'ساعة واحدة',
                                                '1440': 'يوم واحد',
                                                '10080': 'أسبوع',
                                                '0': 'حتى إعادة السماح',
                                              })
                                            : '0';
                                        if (duration == null ||
                                            !mounted ||
                                            !valid)
                                          return;
                                        await extra('Mute', {
                                          'minutes': int.parse(duration),
                                          'member': key,
                                          'enabled': enabled,
                                        });
                                        m['quiet'] = enabled;
                                        if (mounted && valid) await load();
                                      } catch (e) {
                                        if (c.mounted)
                                          message(
                                            c,
                                            e is String
                                                ? e
                                                : 'تعذّر تعديل الكتم',
                                          );
                                      } finally {
                                        if (c.mounted)
                                          refresh(() => updating.remove(key));
                                      }
                                    },
                            ),
                        ],
                      ),
                      trailing: grants && m['manager'] == false && key is String
                          ? Semantics(
                              label: 'السماح ببدء الاتصال لـ ${m['name']}',
                              child: Switch.adaptive(
                                value: m['canStart'] == true,
                                activeTrackColor: teal,
                                onChanged: updating.contains(key)
                                    ? null
                                    : (v) async {
                                        if (!valid) return;
                                        refresh(() => updating.add(key));
                                        try {
                                          await extra('Grant', {
                                            'member': key,
                                            'enabled': v,
                                          });
                                          if (!mounted || !valid) return;
                                          if (c.mounted)
                                            refresh(() => m['canStart'] = v);
                                          await load();
                                        } catch (e) {
                                          if (mounted)
                                            message(
                                              context,
                                              e is String
                                                  ? e
                                                  : 'تعذر تغيير صلاحية الاتصال',
                                            );
                                        } finally {
                                          if (c.mounted)
                                            refresh(() => updating.remove(key));
                                        }
                                      },
                              ),
                            )
                          : m['emoji'] != null
                          ? Text(
                              m['emoji'],
                              style: const TextStyle(fontSize: 21),
                            )
                          : null,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void reactors(RowData e) {
    final people = [
      for (final r in rows(e['reactions']))
        for (final p in rows(r['people'])) {...p, 'emoji': r['emoji']},
    ];
    peopleSheet('التفاعلات', people);
  }

  Widget readFaces(RowData e) {
    final people = seen(e, latest: true);
    if (people.isEmpty) return const SizedBox.shrink();
    return Semantics(
      label: 'شاهد الرسالة ${people.length}',
      button: true,
      child: InkWell(
        borderRadius: radius(14),
        onTap: () => peopleSheet('شاهد الرسالة', seen(e)),
        child: Padding(
          padding: const EdgeInsets.only(top: 5, bottom: 3),
          child: Wrap(
            spacing: 3,
            children: [
              for (final m in people.take(9)) face(m, 21),
              if (people.length > 9)
                Container(
                  constraints: const BoxConstraints(
                    minWidth: 21,
                    minHeight: 21,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xffdaece9),
                    borderRadius: radius(12),
                  ),
                  child: Text(
                    '+${people.length - 9}',
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.center,
                    style: font(12, FontWeight.w700, teal),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
