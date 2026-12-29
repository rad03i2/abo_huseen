part of 'data.dart';

// Keep the frequently renewed session small. The native work file has its
// own authenticated encryption and is addressed by deployment/role/account.
class _WorkFile implements SessionVault {
  _WorkFile(this.owner);
  final String owner;
  @override
  Future<RowData?> load() async {
    final json = await runtime.invokeMethod<String>('workLoad', owner);
    return json == null ? null : jsonDecode(json) as RowData;
  }

  @override
  Future<void> save(RowData data) async {
    final json = jsonEncode(data);
    await runtime.invokeMethod<void>('workSave', [
      owner,
      json,
      rows(data['queue']).isNotEmpty && data['issue'] == '',
    ]);
  }

  @override
  Future<void> wipe() => runtime.invokeMethod<void>('workClear', owner);
}

const offlineActions = {
  'postWorkerPayment': 'دفعة أو سلفة',
  'recordWorkerReturn': 'استرجاع مبلغ',
  'saveAttendanceBatch': 'يوميات العمال',
  'createWorkBatch': 'تسجيل شغل',
  'receiveContractorPayment': 'قبض من المقاول',
  'requestAdvance': 'طلب سلفة',
  'requestCorrection': 'طلب تصحيح',
  'cancelRequest': 'إلغاء طلب',
  'createWorker': 'إضافة عامل',
  'editWorker': 'تحديث العامل',
  'setTerms': 'شروط الأجر',
  'reviewRequest': 'قرار طلب',
  'correctWork': 'تصحيح الشغل',
  'adjust': 'تسوية',
  'priceAttendance': 'تسعير يومية',
  'priceWork': 'تسعير الشغل',
  'refundContractorPayment': 'رد مبلغ للمقاول',
  'allocateExistingReceipt': 'توزيع سند',
  'chatSend': 'رسالة للمجموعة',
  'commRead': 'قراءة الإشعارات',
  'chatRead': 'قراءة المحادثة',
};

const _messages = {'chatSend', 'commRead', 'chatRead'};
RowData _copy(RowData d) => jsonDecode(jsonEncode(d)) as RowData;

class _Journal {
  SessionVault? file;
  String owner = '';
  RowData drafts = {};
  int lastRoomCheck = 0;
  List<RowData> queue = [];
  final views = <RowData>[];
  String issue = '';
  bool busy = false, storageFailed = false;
  Future<void>? running;
  Timer? saveLater;
  void stop() => saveLater?.cancel();
}

extension LocalWork on Session {
  List<RowData> get pendingWork => List.unmodifiable(_journal.queue);
  String get syncProblem => _journal.issue;
  bool get syncing => _journal.busy;
  bool get storageProblem => _journal.storageFailed;
  bool get canStore => _journal.file != null && !_journal.storageFailed;
  bool canQueue(String action) =>
      canStore && offlineActions.containsKey(action);
  String get _identity {
    String subject = '';
    try {
      final part = (auth['token'] as String).split('.')[1];
      subject =
          jsonDecode(
                utf8.decode(base64Url.decode(base64Url.normalize(part))),
              )['sub']
              as String;
    } catch (_) {
      // Demo/test transports can use opaque tokens.
    }
    return jsonEncode([url, manager, auth['username'], subject]);
  }

  Future<bool> _openJournal({required bool startup}) async {
    if (!active ||
        auth['username'] == null ||
        (local == null && vault is! AndroidSessionVault))
      return false;
    _journal.stop();
    final book = _journal = _Journal();
    book.owner = _identity;
    book.file = local ?? _WorkFile(book.owner);
    try {
      final stored = await book.file!.load();
      if (book != _journal ||
          _disposed ||
          stored == null ||
          stored['owner'] != book.owner)
        return false;
      book.queue = rows(stored['queue']).toList();
      book.issue = stored['issue'] ?? '';
      final saved = stored['view'] as RowData?;
      if (saved == null || saved.isEmpty) return false;
      book.views.addAll([saved, ...rows(stored['views'])]);
      if (!startup) return false;
      data = saved;
      homeData = stored['home'] ?? {};
      book.lastRoomCheck = stored['lastRoomCheck'] ?? 0;
      book.drafts = stored['drafts'] ?? {};
      final age = DateTime.now().millisecondsSinceEpoch - book.lastRoomCheck;
      if (age >= 0 && age < 86400000) communication = stored['comm'] ?? {};
      availableMonths.addAll((stored['months'] as List? ?? []).cast<String>());
      updated = stored['updated'] ?? '';
      _rollDay();
      return true;
    } catch (_) {
      book.storageFailed = true;
      return false;
    }
  }

  void _rollDay() {
    if (data.isEmpty || data['today'] == baghdad) return;
    // Keep the actual range on cached totals until the server returns a
    // fresh report. The attendance form can still accept today's shifts.
    for (final view in [data, homeData]) {
      if (view.isEmpty || view['today'] == baghdad) continue;
      if (view['from'] == view['today'] && view['to'] == view['today'])
        view['_roll'] = true;
      view['today'] = baghdad;
      for (final w in rows(view['workers'])) {
        w['day'] = rows(w['history'])
            .where((e) => e['date'] == baghdad && e['kind'] == 'attendance')
            .firstOrNull;
        w['todayPayments'] = 0;
      }
    }
  }

  Future<void> _saveWork({bool durable = false}) async {
    final book = _journal;
    final file = book.file;
    if (file == null || !active || _disposed || book.storageFailed) {
      if (durable) throw 'التخزين المحلي غير متاح';
      return;
    }
    book.stop();
    try {
      await file.save({
        'owner': book.owner,
        'view': data,
        'views': book.views.where((r) => !identical(r, data)).toList(),
        'months': availableMonths.toList(),
        'home': homeData,
        'drafts': book.drafts,
        'lastRoomCheck': book.lastRoomCheck,
        'comm': {...communication}
          ..remove('rings')
          ..remove('meeting')
          ..remove('callActive')
          ..remove('canStart'),
        'updated': updated,
        'queue': book.queue,
        'issue': book.issue,
      });
    } catch (_) {
      if (durable) throw 'تعذّر الحفظ على الهاتف. راجع المساحة المتاحة.';
      book.storageFailed = true;
      _tell();
    }
  }

  RowData? roomDraft(String key) {
    final d = _journal.drafts[key];
    if (d is! RowData) return null;
    final age = DateTime.now().millisecondsSinceEpoch - (d['at'] as int);
    return age >= 0 && age < 86400000 ? d : null;
  }

  Future<void> storeRoomDraft(
    String key,
    RowData? value, {
    bool durable = false,
  }) async {
    if (value == null) {
      _journal.drafts.remove(key);
    } else {
      _journal.drafts[key] = {
        ...value,
        'at': DateTime.now().millisecondsSinceEpoch,
      };
    }
    if (durable && canStore) {
      await _saveWork(durable: true);
    } else {
      _later();
    }
  }

  void _later() {
    if (!canStore || _disposed || !active) return;
    _journal.stop();
    _journal.saveLater = Timer(
      const Duration(milliseconds: 500),
      () => unawaited(_saveWork()),
    );
  }

  void _rememberView(RowData r) {
    if (!canStore || r['project'] == null) return;
    final list = _journal.views;
    list.removeWhere(
      (e) =>
          e['project']?['id'] == r['project']['id'] &&
          (e['version'] != r['version'] ||
              (e['from'] == r['from'] && e['to'] == r['to'])),
    );
    list.insert(0, r);
    if (list.length > 10) list.removeRange(10, list.length);
  }

  RowData? _cachedView(dynamic id, String start, String end) {
    if (!canStore) return null;
    for (final r in [data, ..._journal.views, homeData]) {
      if (r.isNotEmpty &&
          r['project']?['id'] == id &&
          r['from'] == start &&
          r['to'] == end)
        return r;
    }
    return null;
  }

  RowData? savedDay(String id, String date) {
    for (final q in _journal.queue.reversed) {
      if (q['action'] != 'saveAttendanceBatch' ||
          q['project'] != project['id'] ||
          q['date'] != date)
        continue;
      final row = rows(
        q['args']['rows'],
      ).where((e) => e['worker'] == id).firstOrNull;
      if (row != null) return row;
    }
    return null;
  }

  Future<RowData> attendanceView(String day) async {
    final cached = _cachedView(project['id'], day, day);
    if (!offline) {
      try {
        return await read(start: day, end: day);
      } catch (e) {
        if (e != disconnected) rethrow;
      }
    }
    if (cached != null) return cached;
    // Current-day attendance is supplied even in an older report range.
    if (day != today && (day.compareTo(from) < 0 || day.compareTo(to) > 0))
      throw 'افتح يوميات هذا التاريخ مرة مع الإنترنت أولاً';
    return {
      'workers': [
        for (final w in workers)
          {
            ...w,
            'history': [
              if (w['day']?['date'] == day) w['day'],
              ...rows(w['history']).where((e) => e['date'] == day),
            ],
          },
      ],
    };
  }

  Future<RowData> _enqueue(RowData command) async {
    final book = _journal;
    final op = command['action'];
    if (!canQueue(op) ||
        command['project'] != project['id'] ||
        command['project'] == null ||
        command['key'] is! String ||
        command['args'] is! Map)
      throw disconnected;
    if (book.busy) throw 'المزامنة جارية. أعد المحاولة بعد قليل';
    final q = _copy({
      for (final k in ['action', 'project', 'key', 'version', 'date', 'args'])
        k: command[k],
    });
    if (book.queue.any((e) => e['key'] == q['key'])) return {'queued': true};
    if (book.queue.length >= 300) throw 'أكمل المزامنة قبل إضافة حركات جديدة';
    if (op == 'saveAttendanceBatch') {
      for (final row in rows(q['args']['rows'])) {
        if (savedDay(row['worker'], q['date']) != null)
          throw 'هذه اليومية محفوظة على الهاتف. انتظر مزامنتها قبل تعديلها.';
      }
    }
    book.busy = true;
    try {
      book.queue.add(q);
      try {
        await _saveWork(durable: true);
      } catch (_) {
        book.queue.remove(q);
        rethrow;
      }
      if (book != _journal) throw 'تغيّر الحساب';
      return {'queued': true};
    } finally {
      book.busy = false;
      _tell();
    }
  }

  Future<void> _drain() async {
    final book = _journal;
    if (book.running != null) return book.running!;
    if (book.busy ||
        book.queue.isEmpty ||
        book.issue.isNotEmpty ||
        !active ||
        _disposed ||
        _paused)
      return;
    final task = _drainNow(book);
    book.running = task;
    try {
      await task;
    } finally {
      book.running = null;
    }
  }

  Future<void> _drainNow(_Journal book) async {
    book.busy = true;
    _tell();
    try {
      while (book == _journal &&
          book.queue.isNotEmpty &&
          active &&
          !_disposed &&
          !_paused) {
        final q = book.queue.first;
        final message = _messages.contains(q['action']);
        // Persist the exact request before its first transmission. A lost
        // response is retried with the original key, version and payload.
        if (q['_sent'] != true) {
          q['_sent'] = true;
          await _saveWork(durable: true);
        }
        if (book != _journal || _disposed) return;
        final payload = Map<String, dynamic>.of(q)..remove('_sent');
        RowData result;
        try {
          result = await call(payload);
        } catch (e) {
          if (book != _journal || e == disconnected || _disposed) return;
          book.issue = e is String ? e : 'تعذّرت المزامنة';
          await _saveWork(durable: true);
          return;
        }
        if (book != _journal || _disposed) return;
        book.queue.removeAt(0);
        if (!message && result['version'] is int) {
          // Advance only through our own confirmed consecutive commits.
          for (final next in book.queue) {
            if (!_messages.contains(next['action']) &&
                next['_sent'] != true &&
                next['version'] == q['version']) {
              next['version'] = result['version'];
            }
          }
        }
        await _saveWork(durable: true);
      }
    } catch (_) {
      book.storageFailed = true;
    } finally {
      book.busy = false;
      _tell();
    }
  }

  Future<void> resolvePending({required bool resubmit}) async {
    final book = _journal;
    if (book.busy || book.issue.isEmpty || book.queue.isEmpty) return;
    final q = book.queue.first;
    if (resubmit && (offline || project['id'] != q['project']))
      throw 'اتصل بالإنترنت وافتح المشروع المعني أولاً';
    final previous = _copy(q), issue = book.issue;
    if (resubmit) {
      q['version'] = data['version'];
      q.remove('_sent');
    } else {
      book.queue.removeAt(0);
    }
    book.issue = '';
    try {
      await _saveWork(durable: true);
    } catch (_) {
      if (resubmit) book.queue.removeAt(0);
      book.queue.insert(0, previous);
      book.issue = issue;
      rethrow;
    }
    _tell();
    await retry();
  }
}
