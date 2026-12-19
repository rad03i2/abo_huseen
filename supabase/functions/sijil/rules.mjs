export class Invalid extends Error {}
export function check(ok, message = "راجع الحقول المطلوبة") {
  if (!ok) throw new Invalid(message);
}
export const id = () => crypto.randomUUID();
export const today = () =>
  new Date(Date.now() + 10800000).toISOString().slice(0, 10);
export function date(s) {
  check(
    /^\d{4}-\d\d-\d\d$/.test(s) &&
      !isNaN(Date.parse(s)) &&
      new Date(s).toISOString().startsWith(s) &&
      s >= "1900-01-01" &&
      s < "2200",
    "تاريخ غير صحيح",
  );
  return s;
}
export function offset(s, n) {
  return new Date(Date.parse(date(s)) + n * 86400000)
    .toISOString()
    .slice(0, 10);
}
export function days(a, b) {
  check(date(b) >= date(a) && offset(a, 366) >= b, "اختر فترة لا تتجاوز سنة");
  let out = [];
  for (let d = a; d <= b; d = offset(d, 1)) out.push(d);
  return out;
}
export function num(v, min = 1, max = 1e12) {
  check(
    Number.isSafeInteger(v) && v >= min && v <= max,
    "تحقق من المبلغ أو العدد",
  );
  return v;
}
export function str(v, required = false) {
  check(typeof (v ?? "") === "string" && (v ?? "").length <= 300);
  const s = (v ?? "").trim();
  check(!required || s.length);
  return s;
}
export function one(v, values) {
  check(values.includes(v));
  return v;
}
export const sum = (rows, get) =>
  num(
    rows.reduce((a, x) => a + get(x), 0),
    -Number.MAX_SAFE_INTEGER,
    Number.MAX_SAFE_INTEGER,
  );
export function round(a, b) {
  const n = BigInt(a),
    d = BigInt(b);
  return num(
    Number((n < 0n ? -1n : 1n) * ((2n * (n < 0n ? -n : n) + d) / (2n * d))),
    -1e14,
    1e14,
  );
}
export const categories = [
  "الأساسات",
  "دنك الطابق الأول",
  "سقف الطابق الأول",
  "دنك الطابق الثاني",
  "سقف الطابق الثاني",
];
export const states = [
  "كامل",
  "نصف",
  "ساعات",
  "غياب",
  "إجازة مدفوعة",
  "إجازة غير مدفوعة",
];
export const latest = (versions, d) =>
  versions
    .filter((v) => v.date <= d)
    .sort((a, b) => b.date.localeCompare(a.date))[0];
export function terms(a, d) {
  return {
    date: d,
    day: a.day == null ? null : num(a.day),
    standard: num(a.standard, 1, 1440),
    extra: a.extra == null ? null : num(a.extra, 1, a.factor ? 10000 : 1e9),
    factor: a.factor === true,
    paid: a.paid === true,
  };
}
export function wage(t, a) {
  check(t, "لا توجد شروط سارية لهذا التاريخ");
  const state = one(a.state, states),
    S = t.standard,
    D = t.day,
    work = states.indexOf(state) < 3,
    paid = state === states[4];
  check(!paid || t.paid, "لم تُعتمد الإجازة المدفوعة");
  let minutes =
    state === "كامل"
      ? S
      : state === "نصف"
        ? S / 2
        : state === "ساعات"
          ? num(a.minutes, 1, S)
          : 0;
  check(Number.isInteger(minutes), "أدخل المدة بالدقائق لهذا اليوم");
  const overtime = num(a.overtime ?? 0, 0, 1440);
  check(
    minutes + overtime <= 1440 &&
      (!overtime || (work && a.confirmExtra === true)),
    "تحقق من الإضافي ومدة اليوم",
  );
  const segments = (a.segments ?? [])
    .map((s) => ({
      start: num(s.start, 0, 1439),
      end: num(s.end, 1, 1440),
      pause: num(s.pause ?? 0, 0, 1439),
      location: str(s.location),
      project: s.project == null ? undefined : str(s.project, true),
    }))
    .sort((a, b) => a.start - b.start);
  if (segments.length) {
    check(
      work &&
        segments.every(
          (s, i) =>
            s.start + s.pause < s.end && (!i || s.start >= segments[i - 1].end),
        ),
      "وقت متداخل أو غير صالح",
    );
    check(
      sum(segments, (s) => s.end - s.start - s.pause) === minutes + overtime,
      "الوقت الصافي لا يطابق المدة والإضافي",
    );
  }
  const regular = !work ? 0 : D == null ? null : round(D * minutes, S);
  const leave = paid ? D : 0;
  const extra = !overtime
    ? 0
    : t.extra == null
      ? null
      : t.factor
        ? D == null
          ? null
          : round(BigInt(D) * BigInt(overtime) * BigInt(t.extra), S * 100)
        : round(t.extra * overtime, 60);
  return {
    state,
    terms: t,
    minutes,
    overtime,
    segments,
    location: segments.length
      ? segments.map((s) => s.location).join("، ")
      : str(a.location),
    regular,
    leave,
    extra,
    pending: [regular, leave, extra].includes(null),
    amount: (regular ?? 0) + (extra ?? 0) + (leave ?? 0),
  };
}
export function settle(entries) {
  const jobs = new Map(),
    receipts = new Map(),
    allocations = [];
  for (const e of entries) {
    if (e.kind === "work") jobs.set(e.id, { ...e, allocated: 0 });
    if (e.kind === "receipt")
      receipts.set(e.id, { ...e, available: -e.amount, returned: 0 });
    if (e.kind === "refund") {
      const r = receipts.get(e.receipt);
      check(r, "السند غير موجود");
      r.available -= e.amount;
      r.returned += e.amount;
    }
    if (e.kind === "allocation") {
      const j = jobs.get(e.job),
        r = receipts.get(e.receipt);
      check(
        j && r && e.date >= j.date && e.date >= r.date,
        "تحقق من الإنجاز والسند وتاريخ التوزيع",
      );
      r.available -= e.value;
      j.allocated += e.value;
      allocations.push(e);
    }
  }
  for (const j of jobs.values()) {
    check(j.allocated >= 0 && j.allocated <= j.amount, "تجاوزت حق الفقرة");
    j.full = j.price ? Math.floor(j.allocated / j.price) : 0;
    j.partial = j.price && j.allocated % j.price ? 1 : 0;
    j.unknown = j.price ? 0 : j.qty;
    j.remaining = j.amount - j.allocated;
  }
  for (const r of receipts.values())
    check(
      r.available >= 0 && r.returned <= -r.amount,
      "المتاح للتوزيع أقل من المبلغ",
    );
  return {
    jobs: [...jobs.values()],
    receipts: [...receipts.values()],
    allocations,
  };
}
export function totals(rows, from, to) {
  const period = rows.filter((e) => e.date >= from && e.date <= to);
  const opening = sum(
    rows.filter((e) => e.date < from),
    (e) => e.amount,
  );
  const type = (kind) =>
    sum(
      period.filter((e) => e.kind === kind),
      (e) => e.amount,
    );
  const attendance = period.filter((e) => e.kind === "attendance");
  let balance = opening;
  const history = period.map((e) => ({ ...e, balance: (balance += e.amount) }));
  return {
    opening,
    balance,
    history,
    other: type("reverse") + type("adjust") + type("opening"),
    earned: type("attendance"),
    received: -type("payment"),
    returned: type("return"),
    work: type("work"),
    cash: -type("receipt") - type("refund"),
    regular: sum(attendance, (e) => e.regular ?? 0),
    extra: sum(attendance, (e) => e.extra ?? 0),
    leave: sum(attendance, (e) => e.leave ?? 0),
    present: attendance.filter((e) => e.minutes).length,
    equivalent: attendance
      .reduce((a, e) => a + e.minutes / e.terms.standard, 0)
      .toFixed(2),
    pending: rows.filter((e) => e.date <= to && e.pending).length,
  };
}

// Partition the already rounded day, never round a per-minute price.
// Chronological minutes consume the normal shift before any overtime.
export function splitDay(detail, primary) {
  const groups = new Map();
  let regular = 0,
    extra = 0;
  function part(total, paid, from, n) {
    if (!n) return 0;
    if (paid == null) return null;
    const cumulative = (m) => round(BigInt(paid) * BigInt(m), total);
    return cumulative(from + n) - cumulative(from);
  }
  for (const segment of detail.segments) {
    const project = segment.project ?? primary;
    const x = groups.get(project) ?? {
      project,
      minutes: 0,
      overtime: 0,
      regular: 0,
      extra: 0,
      segments: [],
    };
    const net = segment.end - segment.start - segment.pause;
    const r = Math.min(net, detail.minutes - regular),
      e = net - r;
    const value = part(detail.minutes, detail.regular, regular, r);
    const extraPay = part(detail.overtime, detail.extra, extra, e);
    x.regular = value == null || x.regular == null ? null : x.regular + value;
    x.extra = extraPay == null || x.extra == null ? null : x.extra + extraPay;
    regular += r;
    extra += e;
    x.minutes += r;
    x.overtime += e;
    x.segments.push(segment);
    groups.set(project, x);
  }
  check(groups.has(primary), "اختر المشروع الحالي لأحد المقاطع");
  return [...groups.values()].map((x) => ({
    ...detail,
    ...x,
    location: x.segments.map((s) => s.location).join("، "),
    amount: (x.regular ?? 0) + (x.extra ?? 0),
  }));
}
