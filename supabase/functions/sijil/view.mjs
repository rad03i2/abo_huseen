import { scope, scheduled } from "./commands.mjs";
import {
  check,
  date,
  days,
  latest,
  offset,
  settle,
  sum,
  today,
  totals,
} from "./rules.mjs";
export function view(db, user, q = {}, full = false) {
  const { p, allowed } = scope(db, user, q.project);
  const self = user.worker,
    now = today(),
    from = date(q.from ?? now),
    to = date(q.to ?? now);
  days(from, to);
  const out = {
    version: db.version,
    today: now,
    username: user.name,
    projects: allowed.map(({ id, name, archived }) => ({ id, name, archived })),
  };
  if (!p) return out;
  if(q.withLog===true&&!full)out.receiptLog=receiptPage(db,user,p.id,q.logBefore);
  Object.assign(out, {
    from,
    to,
    project: self
      ? {
          id: p.id,
          name: p.name,
          currency: p.currency,
          options: (p.options ?? []).filter((x) => x !== "leave"),
          arabic: p.arabic,
        }
      : p,
  });
  const dates = days(from, to);
  const entries = db.entries
    .filter(
      (e) => !e.void && e.project === p.id && (!self || e.worker === self),
    )
    .sort(
      (a, b) =>
        a.date.localeCompare(b.date) ||
        a.version - b.version ||
        a.order - b.order,
    );
  if (!self) out.availableMonths = [...new Set(entries.map((e) => e.date.slice(0, 7) + "-01"))].sort().reverse();
  const related = new Map();
  for (const e of entries) {
    if (!related.has(e.worker)) related.set(e.worker, []);
    related.get(e.worker).push(e);
  }
  const limit = full ? Infinity : 100;
  function statement(k) {
    const rows = related.get(k) ?? [];
    const t = totals(rows, from, to);
    t.count = t.history.length;
    t.history = t.history.reverse().slice(q.skip ?? 0, (q.skip ?? 0) + limit);
    return t;
  }
  out.workers = db.workers
    .filter((w) => p.members.includes(w.id) && (!self || self === w.id))
    .map((w) => {
      const rows = related.get(w.id) ?? [];
      const sanitize = ({ internal, actor, group, reference, method, ...e }) =>
        e;
      const day = rows.find((e) => e.date === now && e.kind === "attendance");
      const s = statement(w.id);
      const recorded = new Set(
        rows.filter((e) => e.kind === "attendance").map((e) => e.date),
      );
      s.missing = dates.filter(
        (day) =>
          day <= now &&
          day >= w.start &&
          day > (p.cut ?? "") &&
          scheduled(w, p.id, day) &&
          !recorded.has(day),
      ).length;
      s.leaveBalances = [];
      for (const type of ["إجازة مدفوعة", "إجازة غير مدفوعة"]) {
        const v = (w.allowances ?? [])
          .filter((v) => v.project === p.id && v.type === type && v.date <= now)
          .sort(
            (a, b) => b.date.localeCompare(a.date) || b.version - a.version,
          )[0];
        if (!v) continue;
        const leave = rows.filter((e) => e.date >= v.date && e.state === type);
        const used = leave.filter((e) => e.date <= now).length;
        s.leaveBalances.push({
          type,
          from: v.date,
          granted: v.grant,
          carry: v.carry,
          adjustment: v.adjustment,
          used,
          upcoming: leave.length - used,
          remaining: v.grant + v.carry + v.adjustment - used,
        });
      }
      const upcoming = rows
        .filter(
          (e) =>
            e.kind === "attendance" &&
            e.date > now &&
            e.state.startsWith("إجازة"),
        )
        .slice(0, 31);
      if (self)
        return {
          id: w.id,
          name: w.name,
          code: w.code,
          profile: {
            phone: w.phone,
            specialty: w.specialty,
            archived: !!w.archived,
            rates: w.rates,
            schedules: (w.schedules ?? []).filter((v) => v.project === p.id),
          },
          activity: db.audit.filter((e) => e.project === p.id && (e.worker === self || e.after?.id === self)).slice(-30).map(({id, version, action}) => ({id, version, action})),
          totalBalance: totals(rows, now, now).balance,
          todayPayments: totals(rows, now, now).received,
          start: w.start,
          day: day && sanitize(day),
          upcoming: upcoming.map(sanitize),
          ...s,
          history: s.history.map(sanitize),
        };
      return {
        ...w,
        ...s,
        totalBalance: to === now ? s.balance : sum(rows.filter(e => e.date <= now), e => e.amount),
        day,
        upcoming,
        assigned: allowed
          .filter(
            (o) =>
              o.members.includes(w.id) &&
              o.currency === p.currency &&
              !o.archived,
          )
          .map((o) => o.id),
        current: latest(w.rates, to),
      };
    });
  out.requests = db.requests
    .filter((r) => r.project === p.id && (!self || r.worker === self))
    .slice(-limit)
    .reverse()
    .map((r) => ({ ...r }));
  if (!self)
    for (const r of out.requests)
      if (r.type === "correction")
        r.source = entries.find((e) => e.id === r.entry);
  out.closures = db.closures
    .filter((c) => c.project === p.id)
    .map(({ id, date, from, version, reopened }) => ({
      id,
      date,
      from,
      version,
      old: !!reopened,
    }));
  if (self) return out;
  const contract = entries.filter((e) => !e.worker && e.date <= to);
  const { jobs, receipts, allocations } = settle(contract);
  const reversed = new Set(
    contract.filter((e) => e.reverse).map((e) => e.reverse),
  );
  const available = receipts.filter((r) => !reversed.has(r.id));
  out.free = sum(available, (r) => r.available);
  out.categories = p.prices[0].rates.map((r, i) => {
    const all = jobs.filter((e) => e.cat === i),
      recent = all.filter((e) => e.date >= from);
    const counts = (rows) =>
      Object.fromEntries(
        [
          "qty",
          "full",
          "partial",
          "unknown",
          "allocated",
          "remaining",
          "amount",
        ].map((k) => [k, sum(rows, (e) => e[k])]),
      );
    return { ...counts(all), recent: counts(recent), unit: r.unit };
  });
  out.contract = statement(undefined);
  out.short = contract.find((e) => e.kind === "opening" && e.review);
  out.contract.unmatched = !!out.short;
  out.contract.adjustments = sum(
    contract.filter((e) => ["adjust", "reverse"].includes(e.kind)),
    (e) => e.amount,
  );
  out.contract.reconciliation =
    sum(jobs, (j) => j.remaining) -
    out.free +
    sum(
      contract.filter(
        (e) =>
          ["adjust", "opening"].includes(e.kind) ||
          (e.kind === "reverse" && !receipts.some((r) => r.id === e.reverse)),
      ),
      (e) => e.amount,
    );
  check(
    out.contract.reconciliation === out.contract.balance,
    "اختلاف في مطابقة الحساب",
  );

  out.jobs = jobs.reverse().slice(0, limit);
  out.receipts = available.reverse().slice(0, limit);
  out.allocations = allocations.reverse().slice(0, limit);
  out.plans = contract
    .filter((e) => e.kind === "plan")
    .map((e) => ({
      ...e,
      left:
        e.qty -
        sum(
          jobs.filter((j) => j.plan === e.id),
          (j) => j.qty,
        ),
    }))
    .filter((e) => e.left);
  out.audit = db.audit
    .filter((a) => a.project === p.id)
    .slice(-limit)
    .reverse();
  out.others = user.supervisor ? [] : db.workers
    .filter((w) => !p.members.includes(w.id))
    .map(({ name, id, code }) => ({ name, id, code }));
  out.recent = entries
    .filter((e) => e.date >= from && e.date <= to)
    .sort((a, b) => b.version - a.version)
    .slice(0, limit);
  return out;
}

// Project ledger, independent of the currently selected report period.
// Never return raw audit snapshots, account usernames or another worker's rows.
export function receiptPage(db,user,project,before=Number.MAX_SAFE_INTEGER){
  const {p}=scope(db,user,project);
  check(p&&Number.isSafeInteger(before)&&before>0);
  const byGroup=new Map(), requests=new Map();
  for(const e of db.entries){
    if(e.project!==p.id||!e.group||(user.worker&&e.worker!==user.worker))continue;
    if(!byGroup.has(e.group))byGroup.set(e.group,[]);
    const {worker,kind,type,state,amount,qty,cat,date,pending}=e;
    byGroup.get(e.group).push({worker,kind,type,state,amount,qty,cat,date,pending,void:!!e.void,
      ...(!user.worker?{method:e.method,note:e.note,reference:e.reference}:{})});
  }
  for(const r of db.requests){
    if(r.project===p.id&&(!user.worker||r.worker===user.worker))requests.set(r.version,r);
  }
  const items=[];
  for(const event of db.audit.filter(e=>e.project===p.id&&e.version<before).sort((a,b)=>b.version-a.version)){
    const {version,action,date,created}=event;
    const lines=byGroup.get(event.id)??[];
    const request=requests.get(version);
    if(request)lines.push({worker:request.worker,kind:'request',amount:request.amount,type:request.type,state:request.status});
    if(user.worker&&!lines.length&&event.worker!==user.worker)continue;
    if(items.length===40)return {items,more:true};
    items.push({version,action,date,created:created??date+"T00:00:00+03:00",lines,worker:lines[0]?.worker??event.worker});
  }
  return {items,more:false};
}
