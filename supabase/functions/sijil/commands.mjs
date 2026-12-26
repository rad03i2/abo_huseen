import {
  check,
  Invalid,
  date,
  days,
  id,
  latest,
  num,
  one,
  settle,
  str,
  sum,
  terms,
  today,
  wage,
  splitDay,
} from "./rules.mjs";
export const blank = () => ({
  version: 0,
  projects: [],
  workers: [],
  entries: [],
  requests: [],
  closures: [],
  audit: [],
});
export function scope(db, user, project) {
  const allowed = db.projects.filter(
    (p) => (!user.worker || p.members.includes(user.worker)) && (!user.supervisor || user.sites?.includes(p.id)),
  );
  const p =
    allowed.find((p) => p.id === project) ?? (!project ? allowed[0] : null);
  check(
    p || (!allowed.length && !user.worker && !project),
    "لا صلاحية للمشروع",
  );
  return { p, allowed };
}
const workerOps = [
  "requestAdvance",
  "requestLeave",
  "requestCorrection",
  "cancelRequest",
];
export function apply(db, user, q) {
  const { action, args: a = {}, project } = q;
  check(!user.worker || workerOps.includes(action), "للمدير فقط");
  check(
    q.version === db.version,
    "تغيّرت البيانات من جهاز آخر، حدّث وراجع النسخة الجديدة",
  );
  const d = date(q.date),
    now = new Date().toISOString();
  const { p } = scope(db, user, project);
  const actor = user.name,
    version = ++db.version,
    group = id();
  const meta = { project: p?.id, date: d, actor, created: now, version };
  const result = { id: group, version };
  db.audit.push({ ...meta, id: group, action, reason: str(a.reason), ...(!user.worker && typeof a.worker === "string" && p?.members.includes(a.worker) ? { worker: a.worker } : {}) });
  const events = () => db.entries.filter((e) => e.project === p.id && !e.void);
  const get = (k, kind) => {
    check(!events().some((e) => e.reverse === k), "تم عكس السند");
    const x = events().find((e) => e.id === k && (!kind || e.kind === kind));
    check(x, "لم يتم العثور على الحركة");
    return x;
  };
  const worker = (k) => {
    const w = db.workers.find((w) => w.id === k && p.members.includes(k));
    check(w, "العامل غير مرتبط بالمشروع");
    return w;
  };
  function open(day, p = scope(db, user, project).p) {
    check(!p.archived, "المشروع مؤرشف");
    check(
      day >= p.start && (!p.cut || day > p.cut),
      "التاريخ ضمن الدفتر السابق أو قبل بدء العمل",
    );
    check(
      !db.closures.some(
        (c) => c.project === p.id && !c.reopened && day <= c.date,
      ),
      "هذه الفترة مقفلة",
    );
  }
  function add(kind, amount, fields = {}) {
    const e = {
      ...meta,
      id: id(),
      order: db.entries.length,
      group,
      kind,
      amount: num(amount, -1e14, 1e14),
      ...fields,
    };
    db.entries.push(e);
    return e;
  }
  function prices() {
    check(a.rates.length === 5);
    return {
      date: d,
      rates: a.rates.map((r, i) => ({
        unit: i % 2 ? one(r.unit, ["عمود", "مجموعة أعمدة"]) : str(r.unit, true),
        price: r.price == null ? null : num(r.price),
      })),
    };
  }
  function settings() {
    return {
      name: str(a.name, true),
      contractor: str(a.contractor, true),
      label: one(a.label, ["المقاول", "صاحب العمل"]),
      owner: str(a.owner, true),
      currency: str(a.currency, true),
      locations: str(a.locations),
      policy: terms(a, d),
      planning: a.planning === true,
      options: ["advance", "leave", "correction"].filter((t) =>
        a.options?.includes(t),
      ),
      arabic: a.arabic === true,
    };
  }
  function attendance(row, day) {
    open(day);
    const w = worker(row.worker);
    check(!w.archived && w.start <= day, "راجع تاريخ تعيين " + w.name);
    const existing = db.entries.filter(
      (e) =>
        !e.void &&
        e.worker === w.id &&
        e.date === day &&
        e.kind === "attendance",
    );
    const prev = existing.find((e) => e.project === p.id) ?? existing[0];
    if (existing.length > 1) {
      check(
        row.replace === prev.id && row.replaceAll && row.segments?.length > 1,
        "تصحيح يوم موزّع يتطلب مراجعة كل المقاطع والمشاريع",
      );
      for (const old of existing) {
        open(day, scope(db, user, old.project).p);
        old.void = group;
        old.reason = str(row.reason, true);
      }
    }
    if (prev) {
      check(
        prev.id === row.replace && prev.project === p.id,
        "يوجد تسجيل سابق لـ " + w.name + " في " + day,
      );
      prev.void = group;
      prev.reason = str(row.reason, true);
    }
    const detail = wage(latest(w.rates, day), row);
    if (prev)
      Object.assign(db.audit.at(-1), { reason: prev.reason, before: prev.id });
    const parts = detail.segments.length
      ? splitDay(detail, p.id)
      : [{ ...detail, project: p.id }];
    check(
      parts.length === 1 || !detail.pending,
      "أكمل التسعير قبل توزيع اليوم على مشاريع متعددة",
    );
    const sharedDay = id();
    for (const piece of parts) {
      const other = scope(db, user, piece.project).p;
      check(
        other.currency === p.currency && other.members.includes(w.id),
        "تأكد من العملة وتعيين العامل في المشروع",
      );
      open(day, other);
      if (!result.days) result.days = [];
      result.days.push({
        worker: w.id,
        name: w.name + " • " + other.name,
        date: day,
        state: piece.state,
        minutes: piece.minutes,
        overtime: piece.overtime,
        amount: piece.amount,
        pending: piece.pending,
      });
      add("attendance", piece.amount, {
        ...piece,
        sharedDay,
        split: parts.length > 1,
        secondary: other.id !== p.id,
        date: day,
        worker: w.id,
        note: str(row.note),
        internal: str(row.internal),
        replaces: prev?.id,
        reason: prev?.reason,
      });
    }
  }
  function allocate(receipt, lines) {
    get(receipt, "receipt");
    for (const l of lines) {
      const j = get(l.job, "work");
      check(j.price, "العمل يحتاج تسعيراً");
      add("allocation", 0, { job: j.id, receipt, value: num(l.value) });
    }
    settle(events());
  }
  function job(l, opening = false) {
    const cat = num(l.cat, 0, 4),
      qty = num(l.qty, 1, 1000000);
    const r = latest(p.prices, d)?.rates[cat];
    check(r || opening, "حدّد الاتفاق في هذا التاريخ");
    const price = opening ? (l.price == null ? null : num(l.price)) : r.price;
    const fields = {
      cat,
      qty,
      location: str(a.location),
      note: str(a.note),
      unit: r?.unit ?? p.prices[0].rates[cat].unit,
      opening,
    };
    if (a.plan && !opening) {
      check(p.planning);
      return add("plan", 0, fields);
    }
    if (l.plan) {
      const plan = get(l.plan, "plan");
      check(
        plan.cat === cat &&
          plan.date <= d &&
          sum(
            events().filter((e) => e.plan === l.plan),
            (e) => e.qty,
          ) +
            qty <=
            plan.qty,
        "تجاوز الكمية المخططة",
      );
      fields.plan = l.plan;
    }
    return add("work", price == null ? 0 : qty * price, {
      ...fields,
      price,
      pending: price == null,
    });
  }
  const money = () => ({
    reference: str(a.reference),
    note: str(a.note),
    method: str(a.method),
  });
  if (action === "createProject") {
    check(d <= today());
    const project = {
      id: id(),
      ...settings(),
      start: d,
      book: date(a.book),
      members: [],
      prices: [prices()],
    };
    check(project.book >= d);
    db.projects.push(project);
    result.project = project.id;
    db.audit.at(-1).project = project.id;
    return result;
  }
  check(p && project === p.id);
  if (
    ![
      "reopen",
      "opening",
      "expandOpening",
      "archiveProject",
      "cancelRequest",
      "reviewRequest",
      ...workerOps,
    ].includes(action)
  )
    open(d);
  if (
    ![
      "saveAttendanceBatch",
      "setRates",
      "setTerms",
      "createWorkBatch",
      "reviewRequest",
      ...workerOps,
    ].includes(action)
  )
    check(d <= today(), "تاريخ مستقبلي");
  switch (action) {
    case "settings": {
      const opts = settings();
      check(
        opts.currency === p.currency || !events().length,
        "لا يمكن تغيير عملة دفتر قائم",
      );
      Object.assign(p, opts);
      break;
    }
    case "setRates": {
      const v = prices();
      check(!p.prices.some((r) => r.date === d), "هناك نسخة في هذا التاريخ");
      for (const e of events().filter((e) => e.kind === "work"))
        check(e.unit === v.rates[e.cat].unit, "لا تخلط وحدتين في دفتر واحد");
      p.prices.push(v);
      break;
    }
    case "archiveProject":
      p.archived = !p.archived;
      break;
    case "createWorker": {
      const w = {
        id: id(),
        name: str(a.name, true),
        phone: str(a.phone),
        location: str(a.location),
        specialty: str(a.specialty),
        start: d,
        code: "W" + (1001 + db.workers.length),
        rates: [terms(a, d)],
      };
      db.workers.push(w);
      p.members.push(w.id);
      result.worker = w.id;
      if (a.balance) add("opening", num(a.balance, -1e12), { worker: w.id });
      break;
    }
    case "assign":
      check(
        db.workers.some((w) => w.id === a.worker) &&
          !p.members.includes(a.worker),
      );
      p.members.push(a.worker);
      break;
    case "priceAttendance": {
      const e = get(a.entry, "attendance");
      open(e.date);
      check(e.pending, "الأجر مسعّر مسبقاً");
      const rate = terms(
        {
          ...e.terms,
          day: e.terms.day ?? a.day,
          extra: e.terms.extra ?? a.extra,
        },
        e.date,
      );
      const detail = wage(rate, { ...e, confirmExtra: true });
      check(!detail.pending, "أكمل السعر الناقص");
      const before = structuredClone(e);
      Object.assign(e, detail, { reason: str(a.reason, true) });
      Object.assign(db.audit.at(-1), { before, after: { ...e } });
      break;
    }
    case "setTerms": {
      const w = worker(a.worker);
      check(
        d >= w.start && !w.rates.some((t) => t.date === d),
        "تاريخ غير صالح أو مستخدم",
      );
      w.rates.push(terms(a, d));
      break;
    }
    case "editWorker": {
      const w = worker(a.worker);
      const before = { ...w };
      Object.assign(w, {
        name: str(a.name, true),
        phone: str(a.phone),
        specialty: str(a.specialty),
        location: str(a.location),
      });
      Object.assign(db.audit.at(-1), { before, after: { ...w } });
      break;
    }
    case "calendar": {
      const w = worker(a.worker);
      const schedule = [...new Set(a.weekdays.map((i) => num(i, 0, 6)))];
      check(schedule.length > 0, "اختر أيام العمل");
      if (!w.schedules) w.schedules = [];
      check(
        !w.schedules.some((v) => v.date === d && v.project === p.id),
        "توجد نسخة في هذا التاريخ",
      );
      w.schedules.push({ date: d, project: p.id, weekdays: schedule });
      break;
    }
    case "setAllowance": {
      const w = worker(a.worker);
      const type = one(a.type, ["إجازة مدفوعة", "إجازة غير مدفوعة"]);
      if (!w.allowances) w.allowances = [];
      w.allowances.push({
        project: p.id,
        date: d,
        type,
        grant: num(a.grant, 0, 10000),
        carry: num(a.carry, 0, 10000),
        adjustment: num(a.adjustment, -10000, 10000),
        reason: str(a.reason, true),
        version,
      });
      break;
    }
    case "archiveWorker": {
      const w = worker(a.worker);
      w.archived = !w.archived;
      break;
    }
    case "saveAttendanceBatch":
      check(
        a.rows.length && a.rows.length <= 1000,
        "حدد يومية واحدة على الأقل",
      );
      for (const row of a.rows) {
        const day = date(row.date ?? d);
        check(day <= today() || row.state.startsWith("إجازة"));
        try {
          attendance(row, day);
        } catch (e) {
          if (e instanceof Invalid) {
            const name = db.workers.find((w) => w.id === row.worker)?.name;
            throw new Invalid(name ? name + " — " + e.message : e.message);
          }
          throw e;
        }
      }
      break;
    case "createWorkBatch":
      check(
        a.lines.length && a.lines.length <= 100 && (d <= today() || a.plan),
      );
      result.jobs = a.lines.map((l) => job(l));
      result.total = sum(result.jobs, (e) => e.amount);
      result.missing = result.jobs.filter((e) => e.pending).length;
      break;
    case "priceWork":
    case "correctWork": {
      const j = get(a.job, "work");
      open(j.date);
      const reason = str(a.reason, true);
      const price = action === "priceWork" ? num(a.price) : j.price;
      check(action !== "priceWork" || j.pending);
      const qty = action === "correctWork" ? num(a.qty) : j.qty;
      check(!j.plan || qty <= j.qty);
      const before = { ...j };
      const linked = events().filter(
        (e) => e.kind === "allocation" && e.job === j.id,
      );
      let excess = sum(linked, (e) => e.value) - qty * (price ?? 0);
      if (excess > 0) {
        check(
          a.release === true,
          "فعّل إعادة الفائض للسند وراجع الأثر قبل التخفيض",
        );
        result.released = [];
        for (const line of linked.filter((e) => e.value > 0).reverse()) {
          const live =
            line.value +
            sum(
              linked.filter((e) => e.undo === line.id),
              (e) => e.value,
            );
          const value = Math.min(excess, live);
          if (!value) continue;
          open(line.date);
          add("allocation", 0, {
            date: line.date,
            job: j.id,
            receipt: line.receipt,
            value: -value,
            undo: line.id,
            reason,
          });
          result.released.push({
            cat: j.cat,
            value,
            receipt: line.receipt,
            date: line.date,
          });
          excess -= value;
          if (!excess) break;
        }
        let balance = 0;
        const timeline = new Map();
        for (const e of events().filter((e) => e.job === j.id))
          timeline.set(e.date, (timeline.get(e.date) ?? 0) + e.value);
        for (const date of [...timeline.keys()].sort()) {
          balance += timeline.get(date);
          check(
            balance >= 0 && balance <= qty * (price ?? 0),
            "راجع التخصيصات التاريخية المتعارضة أولاً",
          );
        }
      }
      Object.assign(j, {
        qty,
        price,
        pending: price == null,
        amount: num(qty * (price ?? 0), 0, 1e14),
        reason,
      });
      settle(events());
      Object.assign(db.audit.at(-1), { before, after: { ...j } });
      break;
    }
    case "postWorkerPayment":
    case "recordWorkerReturn": {
      const w = worker(a.worker),
        pay = action === "postWorkerPayment";
      check(d >= w.start);
      const amount = num(a.amount) * (pay ? -1 : 1);
      const before = sum(
        events().filter((e) => e.worker === w.id && e.date <= d),
        (e) => e.amount,
      );
      check(
        (pay ? before + amount >= 0 : before + amount <= 0) ||
          a.confirm === true,
        "راجع اتجاه الرصيد وأكّد المبلغ الزائد",
      );
      if (pay && before + amount < 0)
        check(a.type === "سلفة", "صنّف المبلغ الزائد سلفة");
      if (!pay && before + amount > 0)
        check(["إرجاع", "إرجاع زائد"].includes(a.type), "صنّف الاسترجاع الزائد");
      if (a.request) {
        const r = db.requests.find(
          (r) => r.id === a.request && r.worker === w.id && r.project === p.id,
        );
        check(
          pay &&
            a.type === "سلفة" &&
            r?.status === "مقبول" &&
            r.type === "advance" &&
            r.amount === a.amount,
          "راجع طلب السلفة",
        );
        r.status = "تم التسليم";
      }
      if (a.link) {
        check(!pay && get(a.link, "payment").worker === w.id);
      }
      result.receipt = add(pay ? "payment" : "return", amount, {
        worker: w.id,
        type: str(a.type, true),
        ...money(),
        request: a.request,
        link: a.link,
      }).id;
      Object.assign(result, { before, after: before + amount });
      break;
    }
    case "receiveContractorPayment": {
      const receipt = add("receipt", -num(a.amount), money()).id;
      allocate(receipt, a.lines ?? []);
      result.receipt = receipt;
      break;
    }
    case "allocateExistingReceipt":
      check(a.lines.length);
      allocate(a.receipt, a.lines);
      break;
    case "undoAllocation": {
      const e = get(a.entry, "allocation");
      check(e.value > 0 && d >= e.date);
      const value =
        e.value +
        sum(
          events().filter((x) => x.undo === e.id),
          (x) => x.value,
        );
      check(value > 0, "تم العكس سابقاً");
      add("allocation", 0, {
        value: -value,
        undo: e.id,
        job: e.job,
        receipt: e.receipt,
        reason: str(a.reason, true),
      });
      break;
    }
    case "refundContractorPayment": {
      const r = get(a.receipt, "receipt"),
        amount = num(a.amount);
      const { receipts, allocations } = settle(events());
      const item = receipts.find((e) => e.id === r.id);
      result.released = [];
      check(
        d >= r.date && amount <= -r.amount - item.returned,
        "المبلغ أعلى من السند",
      );
      let rest = amount - item.available;
      for (const e of allocations
        .filter((e) => e.receipt === r.id && e.value > 0)
        .reverse()) {
        if (rest <= 0) break;
        check(a.confirm && d >= e.date, "راجع التخصيصات وتاريخ الرد");
        const value = Math.min(
          rest,
          e.value +
            sum(
              allocations.filter((x) => x.undo === e.id),
              (x) => x.value,
            ),
        );
        if (value)
          result.released.push({ job: e.job, value, cat: get(e.job).cat });
        if (value)
          add("allocation", 0, {
            value: -value,
            undo: e.id,
            job: e.job,
            receipt: r.id,
          });
        rest -= value;
      }
      add("refund", amount, { receipt: r.id, ...money() });
      settle(events());
      break;
    }
    case "adjust": {
      if (a.worker) worker(a.worker);
      check(a.amount && a.confirm);
      add("adjust", num(a.amount, -1e12), {
        worker: a.worker || undefined,
        reason: str(a.reason, true),
      });
      break;
    }
    case "reverseEntry": {
      const e = get(a.entry);
      open(e.date);
      check(
        ["adjust", "receipt", "payment", "return"].includes(e.kind) &&
          !e.opening &&
          d >= e.date &&
          !events().some(
            (x) => x.reverse === e.id || x.receipt === e.id || x.link === e.id,
          ),
        "راجع الارتباطات أو العكس السابق",
      );
      check(!e.request, "لا يمكن عكس سند طلب مرتبط مباشرة");
      add("reverse", -e.amount, {
        reverse: e.id,
        worker: e.worker,
        reason: str(a.reason, true),
      });
      break;
    }
    case "expandOpening":
    case "opening": {
      let previous;
      if (action === "expandOpening") {
        previous = events().find(
          (e) => !e.worker && e.kind === "opening" && e.review,
        );
        check(
          previous &&
            previous.date === p.cut &&
            d === p.cut &&
            !a.short &&
            !db.closures.some(
              (c) => c.project === p.id && !c.reopened && d <= c.date,
            ),
        );
        previous.void = group;
        previous.reason = str(a.reason, true);
        p.cut = null;
      }
      check(
        !p.cut &&
          d >= p.start &&
          d <= today() &&
          !events().some((e) => e.date <= d) &&
          !db.closures.some((c) => c.project === p.id && !c.reopened),
        "افتتاح مكرر أو فترة مستخدمة",
      );
      p.cut = d;
      if (a.short) {
        add("opening", num(a.balance, -1e12), {
          reference: str(a.reference),
          review: true,
        });
        break;
      }
      for (const line of a.lines) {
        const j = job(line, true),
          full = num(line.full ?? 0, 0, j.qty),
          part = num(line.partial ?? 0, 0);
        if (!j.price) {
          check(!part);
          j.reported = full;
          continue;
        }
        check(part < j.price);
        const value = j.price * full + part;
        if (value)
          allocate(add("receipt", -value, { opening: true }).id, [
            { job: j.id, value },
          ]);
      }
      if (a.general) add("receipt", -num(a.general), { opening: true });
      if (previous) {
        const diff =
          sum(
            events().filter((e) => e.group === group),
            (e) => e.amount,
          ) - previous.amount;
        check(diff === 0, "فرق المطابقة " + diff + "، راجع تفاصيل الدفتر");
      }
      check(a.lines.length || a.general, "أدخل كميات أو سحبات للافتتاح");
      break;
    }
    case "requestAdvance":
    case "requestCorrection":
    case "requestLeave": {
      const w = worker(user.worker);
      check(!w.archived);
      const type = {
        requestAdvance: "advance",
        requestCorrection: "correction",
        requestLeave: "leave",
      }[action];
      check(p.options.includes(type) && !p.archived, "الطلبات غير مفعلة");
      const r = {
        ...meta,
        id: id(),
        type,
        worker: w.id,
        note: str(a.note, type === "correction"),
        status: "قيد المراجعة",
      };
      if (type === "advance") r.amount = num(a.amount);
      if (type === "leave") {
        days(d, a.end);
        r.end = a.end;
        r.paid = a.paid === true;
      }
      if (type === "correction") {
        check(get(a.entry).worker === w.id);
        r.entry = a.entry;
      }
      db.requests.push(r);
      result.request = r.id;
      break;
    }
    case "cancelRequest":
    case "reviewRequest": {
      const r = db.requests.find(
        (r) => r.id === a.request && r.project === p.id,
      );
      check(r?.status === "قيد المراجعة", "حُسم الطلب مسبقاً");
      if (action === "cancelRequest") {
        check(user.worker === r.worker);
        r.status = "ملغى";
        break;
      }
      r.reply = str(a.reply, true);
      r.status = a.accept ? "مقبول" : "مرفوض";
      if (a.accept && r.type === "correction") {
        const e = get(r.entry);
        check(e.worker === r.worker);
        if (e.kind === "attendance") {
          attendance(
            { ...a.row, worker: r.worker, replace: e.id, reason: r.reply },
            e.date,
          );
        } else {
          open(d);
          check(d <= today() && a.confirm && a.amount);
          add("adjust", num(a.amount, -1e12), {
            worker: r.worker,
            reason: r.reply,
            request: r.id,
            source: e.id,
          });
        }
      }
      if (a.accept && r.type === "leave")
        for (const day of days(r.date, r.end))
          attendance(
            {
              worker: r.worker,
              state: r.paid ? "إجازة مدفوعة" : "إجازة غير مدفوعة",
              note: r.note,
            },
            day,
          );
      break;
    }
    case "closePeriod": {
      check(d >= p.start, "بداية غير صحيحة");
      check(
        !events().some((e) => e.date <= d && (e.pending || e.review)),
        "بيانات غير مسعرة أو تحتاج مطابقة",
      );
      const from = date(a.from);
      check(
        !db.closures.some(
          (c) => !c.reopened && c.project === p.id && c.date >= from,
        ),
      );
      const range = days(from, d);
      const done = new Set(
        db.entries
          .filter((e) => !e.void && e.kind === "attendance")
          .map((e) => e.date + e.worker),
      );
      for (const k of p.members) {
        const w = worker(k);
        if (!w.archived)
          for (const day of range)
            if (
              day >= w.start &&
              day > (p.cut ?? "") &&
              scheduled(w, p.id, day)
            )
              check(
                done.has(day + k),
                "يومية غير مسجلة • " + w.name + " " + day,
              );
      }
      db.closures.push({
        ...meta,
        from,
        id: id(),
        agreement: structuredClone(p),
        roster: db.workers
          .filter((w) => p.members.includes(w.id))
          .map((w) => structuredClone(w)),
        snapshot: structuredClone(events().filter((e) => e.date <= d)),
      });
      break;
    }
    case "reopen": {
      const c = db.closures.find(
        (c) => c.project === p.id && c.id === a.closure && !c.reopened,
      );
      check(c);
      for (const v of db.closures.filter(
        (v) => v.project === p.id && v.date >= c.date && !v.reopened,
      ))
        v.reopened = { ...meta, reason: str(a.reason, true) };
      break;
    }
    default:
      check(false, "إجراء غير معروف");
  }
  if (
    [
      "receiveContractorPayment",
      "allocateExistingReceipt",
      "refundContractorPayment",
    ].includes(action)
  ) {
    const rows = events().filter((e) => !e.worker && e.date <= d);
    result.after = sum(rows, (e) => e.amount);
    result.before = sum(
      rows.filter((e) => e.group !== group),
      (e) => e.amount,
    );
    result.available = settle(events()).receipts.find(
      (e) => e.id === (result.receipt ?? a.receipt),
    ).available;
  }
  return result;
}

export function scheduled(w, project, day) {
  const policy = latest(
    (w.schedules ?? []).filter((v) => v.project === project),
    day,
  );
  return (
    !policy || policy.weekdays.includes((new Date(day).getUTCDay() + 1) % 7)
  );
}
