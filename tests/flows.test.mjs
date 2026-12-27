import test from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { demo } from "../tools/demo_server/main.mjs";
import { blank, apply } from "../supabase/functions/sijil/commands.mjs";
import {
  wage,
  round,
  offset,
  today,
  id,
  settle,
  totals,
} from "../supabase/functions/sijil/rules.mjs";
import { view } from "../supabase/functions/sijil/view.mjs";
const day = today(),
  start = offset(day, -30);
const args = { username: "manager.test", password: "Demo-Mgr-481!" };
const maher = { username: "maher.test", password: "Demo-Worker-482!" };
const taha = { username: "taha.test", password: "Demo-Worker-483!" };
const t = { day: 40000, standard: 480, extra: 6000, paid: true };
async function env(scenario) {
  const go = demo(scenario);
  const login = (a, role = "worker") => go({ action: "login", args: a, role });
  const m = await login(args, "manager");
  const read = (u = m, options = {}) =>
    go({ ...u, action: "read", from: start, ...options });
  const make = async (action, args, u = m, date = day) => {
    const data = await read(u);
    return {
      ...u,
      action,
      args,
      date,
      project: data.project?.id,
      version: data.version,
      key: id(),
    };
  };
  const run = async (...a) => {
    const r = await go(await make(...a));
    assert.equal(r.error, undefined);
    return r;
  };
  return { m, go, read, make, run, login };
}
test("integer components, hours, overtime and invalid segments", () => {
  assert.equal(round(-5, 2), -3);
  for (const [state, minutes, value] of [
    ["كامل", 480, 40000],
    ["نصف", 240, 20000],
    ["ساعات", 180, 15000],
    ["ساعات", 240, 20000],
    ["ساعات", 360, 30000],
    ["غياب", 0, 0],
    ["إجازة غير مدفوعة", 0, 0],
    ["إجازة مدفوعة", 0, 40000],
  ])
    assert.equal(wage(t, { state, minutes }).amount, value);
  for (const overtime of [120, 180, 240])
    assert.equal(
      wage(t, { state: "كامل", overtime, confirmExtra: true }).extra,
      overtime * 100,
    );
  assert.equal(
    wage(
      { ...t, factor: true, extra: 150 },
      { state: "كامل", overtime: 120, confirmExtra: true },
    ).extra,
    15000,
  );
  assert(
    wage(
      { ...t, extra: null },
      { state: "كامل", overtime: 120, confirmExtra: true },
    ).pending,
  );
  assert.throws(() =>
    wage(t, {
      state: "كامل",
      segments: [
        { start: 1, end: 241 },
        { start: 240, end: 480 },
      ],
    }),
  );
});
test("Maher detailed, private statements and actual PDF content", async () => {
  const { go, m, login, read } = await env("maher");
  const w = await login(maher),
    s = (await read(w)).workers[0];
  assert.deepEqual(
    [s.present, s.equivalent, s.leave, s.earned, s.balance],
    [11, "10.75", 40000, 482000, 142000],
  );
  assert.equal((await read()).workers[0].balance, s.balance);
  assert.equal((await read(await login(taha))).workers[0].balance, 20000);
  const pdf = async (u) => {
    const r = await go({ ...u, action: "pdf", from: start });
    return execFileSync("pdftotext", ["-", "-"], {
      input: Buffer.from(r.pdf, "base64"),
    }).toString();
  };
  const text = await pdf(w),
    contract = await pdf(m);
  assert.match(text, /142,000/);
  assert.doesNotMatch(text, /700,000/);
  assert.match(contract, /400,000/);
  assert.doesNotMatch(contract, /142,000/);
  assert(
    (
      await go({
        ...(await login(taha)),
        action: "pdf",
        args: { worker: s.id },
      })
    ).error,
  );
});
test("assignment, atomic day, historical pay, actual clock and isolation", async () => {
  const { go, login, run, make, read } = await env();
  assert((await login(maher, "manager")).error);
  const a = await login(maher),
    b = await login(taha);
  const worker = (await read(a)).workers[0].id;
  const row = {
    state: "كامل",
    worker,
    internal: "خاص",
    segments: [
      { start: 480, end: 720, location: "الورشة" },
      { start: 720, end: 960, location: "المجمع" },
    ],
  };
  const bad = await make("saveAttendanceBatch", { rows: [row, row] });
  assert((await go(bad)).error);
  assert.equal((await read(a)).workers[0].balance, 0);
  await run("saveAttendanceBatch", { rows: [row] });
  await run("setTerms", { ...t, day: 60000, worker });
  await run("postWorkerPayment", { worker, type: "أجر", amount: 10000 });
  const data = await read(a);
  assert.equal(data.workers[0].balance, 30000);
  assert.equal(data.workers[0].day.segments[0].start, 480);
  assert.match(data.workers[0].day.created, /Z$/);
  assert(!JSON.stringify(data).includes("خاص"));
  assert.equal(data.contract, undefined);
  assert.equal((await read(b)).workers.length, 1);
  assert.equal((await read(b)).workers[0].balance, 20000);
  assert((await go(await make("createWorker", { name: "no" }, b))).error);
});
test("single use activation, rotation, disable live session", async () => {
  const { go, run, make, login, read } = await env();
  const { worker } = await run("createWorker", { ...t, name: "عامل" });
  const username = "new.test";
  const original = await run("createWorkerAccess", { worker, username });
  const second = await run("reissueActivation", {
    worker,
    password: args.password,
  });
  assert((await login({ username, password: original.temporary })).error);
  const credentials = {
    username,
    password: second.temporary,
    next: "different-pass7",
  };
  assert((await login(credentials)).activate);
  const activate = () =>
    go({ role: "worker", action: "activate", args: credentials });
  const out = await Promise.all([activate(), activate()]);
  assert.equal(out.filter((x) => x.token).length, 1);
  const user = out.find((x) => x.token);
  assert.equal((await read(user)).workers[0].id, worker);
  assert((await login(credentials)).error);
  await run("disableAccess", { worker, password: args.password });
  assert((await read(user)).error);
});
test("general receipt, partial allocation, lost response replay, race", async () => {
  const { read, go, make, run } = await env();
  const original = await read();
  const job = original.jobs[0].id;
  assert.deepEqual(
    [
      original.categories[0].qty,
      original.categories[0].full,
      original.contract.balance,
    ],
    [7, 3, 400000],
  );
  const q = await make("receiveContractorPayment", { amount: 150000 });
  const r = await go(q);
  assert.deepEqual(await go(q), r);
  assert((await go({ ...q, args: { amount: 1000 } })).error);
  const before = await read();
  assert.deepEqual(
    [before.free, before.contract.balance, before.categories[0].full],
    [150000, 250000, 3],
  );
  const alloc = await make("allocateExistingReceipt", {
    receipt: r.receipt,
    lines: [{ job, value: 150000 }],
  });
  const race = await Promise.all([go(alloc), go({ ...alloc, key: id() })]);
  assert.equal(race.filter((v) => v.error).length, 1);
  const s = await read();
  assert.deepEqual(
    [
      s.categories[0].full,
      s.categories[0].partial,
      s.free,
      s.contract.balance,
      s.contract.cash,
    ],
    [4, 1, 0, 250000, 450000],
  );
  await run("refundContractorPayment", {
    receipt: r.receipt,
    amount: 50000,
    confirm: true,
  });
  assert.equal((await read()).categories[0].partial, 0);
});
test("old book, mixed prices, credit and refund, monthly carry", async () => {
  const { read, run, make, go } = await env("old");
  const old = (await read()).categories[0];
  assert.equal(old.qty - old.full, 3);
  await run("createWorkBatch", { lines: [{ cat: 0, qty: 2 }] });
  const now = (await read()).categories[0];
  assert.equal(now.qty - now.full, 5);
  assert((await go(await make("opening", { lines: [] }))).error);
  const events = [
    { id: 1, kind: "work", amount: 200000, price: 100000, qty: 2, date: start },
    { id: 2, kind: "work", amount: 360000, price: 120000, qty: 3, date: day },
    { id: 3, kind: "receipt", amount: -220000, date: day },
    ...[1, 2].map((job) => ({
      kind: "allocation",
      receipt: 3,
      job,
      value: job === 1 ? 200000 : 20000,
      date: day,
      amount: 0,
    })),
  ];
  assert.equal(settle(events).jobs[1].remaining, 340000);
  assert.equal(totals(events, start, day).balance, 340000);
  const fresh = await env();
  const payment = await fresh.run("receiveContractorPayment", {
    amount: 500000,
  });
  assert.equal(payment.after, -100000);
  assert.equal(
    (
      await fresh.run("refundContractorPayment", {
        amount: 40000,
        receipt: payment.receipt,
      })
    ).after,
    -60000,
  );
  const closing = [
    { date: start, amount: 400000 },
    { date: day, amount: 200000 },
    { date: day, amount: -150000 },
  ];
  assert.equal(totals(closing, day, day).balance, 450000);
  assert.equal(totals(closing, offset(day, 1), offset(day, 2)).opening, 450000);
});
test("requests do not pay automatically and leave posts once", async () => {
  const { read, run, make, go, login } = await env(),
    w = await login(maher);
  const worker = (await read(w)).workers[0].id;
  const { request } = await run("requestAdvance", { amount: 50000 }, w);
  await run("reviewRequest", { request, accept: true, reply: "نعم" });
  assert.equal((await read(w)).workers[0].balance, 0);
  await run("postWorkerPayment", {
    worker,
    request,
    amount: 50000,
    type: "سلفة",
    confirm: true,
  });
  assert.equal((await read(w)).workers[0].balance, -50000);
  const leave = await run("requestLeave", { paid: true, end: day }, w);
  const review = { request: leave.request, accept: true, reply: "تم" };
  await run("reviewRequest", review);
  assert((await go(await make("reviewRequest", review))).error);
  assert.equal((await read(w)).workers[0].balance, -10000);
});
test("plan, execution, late pricing, closing and reopening", async () => {
  const { run, make, go, read } = await env("empty");
  await run(
    "createProject",
    {
      ...t,
      owner: "مدير",
      start,
      book: start,
      name: "اختبار",
      contractor: "مقاول",
      currency: "د.ع",
      label: "المقاول",
      planning: true,
      rates: ["أساس", "عمود", "سقف", "عمود", "سقف"].map((unit) => ({ unit })),
    },
    undefined,
    start,
  );
  const plan = (
    await run("createWorkBatch", { plan: true, lines: [{ cat: 4, qty: 2 }] })
  ).jobs[0].id;
  const job = (
    await run("createWorkBatch", { lines: [{ cat: 4, qty: 1, plan }] })
  ).jobs[0].id;
  assert.equal((await read()).plans[0].left, 1);
  assert((await go(await make("closePeriod", { from: start }))).error);
  await run("priceWork", { job, price: 100, reason: "سعر متفق" });
  await run("closePeriod", { from: start });
  assert(
    (await go(await make("correctWork", { job, qty: 1, reason: "اختبار" })))
      .error,
  );
  const closure = (await read()).closures[0].id;
  await run("reopen", { closure, reason: "مراجعة" });
  assert((await read()).closures[0].old);
});
test("100 workers and 10000 historical entries, bounded personal projection", () => {
  const db = blank(),
    u = { name: "test" },
    p = { id: id(), name: "test", members: [], prices: [{ rates: [] }] };
  db.projects.push(p);
  for (let i = 0; i < 100; i++) {
    const worker = id();
    p.members.push(worker);
    db.workers.push({ id: worker, rates: [{ ...t, date: start }] });
    for (let j = 0; j < 100; j++)
      db.entries.push({
        id: id(),
        project: p.id,
        date: day,
        worker,
        amount: 1,
        kind: "return",
        version: j,
      });
  }
  const data = view(db, u);
  assert.equal(data.recent.length, 100);
  assert.equal(data.workers.length, 100);
  const prior=view(db,u,{from:offset(day,-1),to:offset(day,-1)});
  assert.equal(prior.workers[0].balance,0);
  assert.equal(prior.workers[0].totalBalance,100);
  const single = view(db, { ...u, worker: p.members[42] });
  assert.equal(single.workers.length, 1);
  assert.equal(single.workers[0].balance, 100);
});
test("one shift across projects, exact component rounding and one overtime threshold", async () => {
  const { go, m, run, read } = await env();
  const initial = await read(),
    project = initial.project.id,
    worker = initial.workers[0].id;
  const second = (
    await run("createProject", {
      ...initial.project,
      ...t,
      book: day,
      name: "فرع آخر",
      rates: initial.project.prices[0].rates,
    })
  ).project;
  const answer = await go({
    ...m,
    key: id(),
    version: (await read()).version,
    action: "assign",
    date: day,
    project: second,
    args: { worker },
  });
  assert(!answer.error);
  const shift = await run("saveAttendanceBatch", {
    rows: [
      {
        worker,
        state: "ساعات",
        minutes: 480,
        overtime: 120,
        confirmExtra: true,
        segments: [
          { start: 300, end: 499, project },
          { start: 499, end: 900, project: second },
        ],
      },
    ],
  });
  assert.equal(shift.days.length, 2);
  const a = (await read(m, { project })).workers[0],
    b = (await read(m, { project: second })).workers[0];
  assert.equal(a.balance + b.balance, 52000);
  assert.equal(a.extra, 0);
  assert.equal(b.extra, 12000);
});
test("opening replacement is exact, backdated receipts cannot alter closed period", async () => {
  const { run, go, read, make } = await env("empty");
  const rates = ["أساس", "عمود", "سقف", "عمود", "سقف"].map((unit) => ({
    unit,
    price: 100000,
  }));
  await run(
    "createProject",
    {
      ...t,
      owner: "مدير",
      name: "الدفتر",
      contractor: "طرف",
      label: "المقاول",
      currency: "د.ع",
      rates,
      book: start,
    },
    undefined,
    start,
  );
  await run(
    "opening",
    { short: true, balance: 300000, reference: "33" },
    undefined,
    start,
  );
  const bad = {
    lines: [{ cat: 0, qty: 35, full: 30, price: 100000 }],
    reason: "مطابقة",
  };
  assert.match(
    (await go(await make("expandOpening", bad, undefined, start))).error,
    /200000/,
  );
  assert.equal((await read()).contract.balance, 300000);
  bad.lines[0].qty = 33;
  await run("expandOpening", bad, undefined, start);
  assert.equal((await read()).contract.balance, 300000);
  const middle = offset(day, -1);
  await run("closePeriod", { from: start }, undefined, middle);
  assert(
    (
      await go(
        await make(
          "receiveContractorPayment",
          { amount: 10 },
          undefined,
          middle,
        ),
      )
    ).error,
  );
  await run("adjust", {
    amount: 50000,
    reason: "اختبار",
    worker: null,
    confirm: true,
  });
  const data = await read();
  assert.equal(data.contract.balance, 350000);
  assert.equal(data.contract.reconciliation, 350000);
});
test("correction, preview, non-retroactive allocation, reversal and frozen rate", async () => {
  const { run, go, read, make, login, m } = await env();
  const w = await login(maher),
    worker = (await read(w)).workers[0].id;
  const args = { rows: [{ worker, state: "نصف" }] };
  const trial = await make("saveAttendanceBatch", args);
  const preview = await go({
    ...trial,
    action: "preview",
    command: trial.action,
  });
  assert.equal(preview.days[0].amount, 20000);
  assert.equal((await read(w)).workers[0].balance, 0);
  await run("saveAttendanceBatch", args);
  const entry = (await read(w)).workers[0].day.id;
  const { request } = await run(
    "requestCorrection",
    { entry, note: "كامل" },
    w,
  );
  await run("reviewRequest", {
    request,
    reply: "تم التصحيح",
    accept: true,
    row: { state: "كامل" },
  });
  assert.equal((await read(w)).workers[0].balance, 40000);
  const { receipt } = await run("postWorkerPayment", {
    worker,
    type: "أجر",
    amount: 100,
  });
  await run("reverseEntry", { entry: receipt, reason: "تصحيح" });
  assert(
    (await go(await make("reverseEntry", { entry: receipt, reason: "تكرار" })))
      .error,
  );
  assert.equal((await read(w)).workers[0].balance, 40000);
  const prior = offset(day, -1);
  const r = await run("receiveContractorPayment", { amount: 50000 }, m, prior);
  const { jobs } = await run(
    "createWorkBatch",
    { lines: [{ cat: 4, qty: 1 }] },
    m,
    prior,
  );
  await run("allocateExistingReceipt", {
    receipt: r.receipt,
    lines: [{ job: jobs[0].id, value: 50000 }],
  });
  assert.equal((await read(m, { to: prior })).free, 50000);
  assert.equal((await read()).free, 0);
});
test("temporary secret expiration and outstanding old session revocation", async () => {
  const { run, login, read } = await env();
  const user = await login(taha);
  const worker = (await read(user)).workers[0].id;
  const r = await run("reissueActivation", {
    worker,
    password: args.password,
    hours: 1,
  });
  assert((await read(user)).error);
  const now = Date.now;
  try {
    Date.now = () => now() + 3600001;
    assert(
      (await login({ username: r.username, password: r.temporary })).error,
    );
  } finally {
    Date.now = now;
  }
});
test("quantity correction releases surplus atomically and leaves cash intact", async () => {
  const { read, make, run, go } = await env();
  const job = (await read()).jobs[0].id;
  const change = { job, qty: 2, reason: "مراجعة العد" };
  assert((await go(await make("correctWork", change))).error);
  const preview = await run("correctWork", { ...change, release: true });
  assert.equal(preview.released[0].value, 100000);
  const now = await read();
  assert.equal(now.contract.cash, 300000);
  assert.equal(now.contract.balance, -100000);
  assert.equal(now.free, 100000);
  assert.equal(now.categories[0].full, 2);
});
test("stored statement stays immutable after reopening and current correction", async () => {
  const { m, read, run, go } = await env("empty");
  await run(
    "createProject",
    {
      ...t,
      owner: "مدير",
      name: "موقع",
      contractor: "مقاول",
      currency: "د.ع",
      label: "المقاول",
      book: start,
      rates: ["أساس", "عمود", "سقف", "عمود", "سقف"].map((unit) => ({
        unit,
        price: 100000,
      })),
    },
    m,
    start,
  );
  const job = (await run("createWorkBatch", { lines: [{ cat: 0, qty: 4 }] }))
    .jobs[0].id;
  await run("closePeriod", { from: start });
  const data = await read();
  const closure = data.closures[0].id;
  await run("reopen", { closure, reason: "بسبب التصحيح" });
  await run("correctWork", { job, qty: 5, reason: "تصحيح" });
  const old = await go({
    ...m,
    project: data.project.id,
    action: "pdf",
    args: { closure, compact: true },
  });
  const text = execFileSync("pdftotext", ["-", "-"], {
    input: Buffer.from(old.pdf, "base64"),
  }).toString();
  assert.match(text, /400,000/);
  assert.doesNotMatch(text, /500,000/);
  assert.equal((await read()).contract.balance, 500000);
});
test("scheduled days and type-specific leave balance exclude future and unpaid days", async () => {
  const { m, read, run, login } = await env();
  const user = await login(maher),
    worker = (await read(user)).workers[0].id;
  const yesterday = offset(day, -1);
  await run(
    "calendar",
    { worker, weekdays: [(new Date(day).getUTCDay() + 1) % 7] },
    m,
    yesterday,
  );
  assert.equal((await read(user, { from: yesterday })).workers[0].missing, 1);
  await run(
    "setAllowance",
    {
      worker,
      type: "إجازة مدفوعة",
      grant: 10,
      carry: 2,
      adjustment: -1,
      reason: "اختبار",
    },
    m,
    yesterday,
  );
  await run("saveAttendanceBatch", {
    rows: [
      { worker, date: yesterday, state: "إجازة غير مدفوعة" },
      { worker, state: "إجازة مدفوعة" },
      { worker, state: "إجازة مدفوعة", date: offset(day, 1) },
    ],
  });
  const balance = (await read(user)).workers[0].leaveBalances[0];
  assert.deepEqual(
    [balance.used, balance.upcoming, balance.remaining],
    [1, 1, 10],
  );
  await run("editWorker", { worker, name: "اسم جديد" });
  const issued = await run("reissueActivation", {
    worker,
    username: "changed.test",
    password: args.password,
  });
  assert(
    (await login({ username: issued.username, password: issued.temporary }))
      .activate,
  );
  assert((await login(maher)).error);
});
