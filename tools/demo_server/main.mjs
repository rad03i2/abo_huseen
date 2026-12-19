import { createServer } from "node:http";
import { scryptSync, randomBytes, timingSafeEqual } from "node:crypto";
import { apply, blank } from "../../supabase/functions/sijil/commands.mjs";
import { id, offset, today } from "../../supabase/functions/sijil/rules.mjs";
import { serve, failure } from "../../supabase/functions/sijil/service.mjs";

export function demo(scenario = "default", day = today()) {
  let db = blank(),
    users = new Map(),
    operations = new Map(),
    queue = Promise.resolve();
  const org = id();
  const store = {
    find: (name) => users.get(name),
    accounts: (o) => [...users.values()].filter((u) => u.org === o),
    save: (u) => {
      for (const [k, v] of users)
        if (v.uid === u.uid && k !== u.name) users.delete(k);
      users.set(u.name, u);
    },
    create: (name, worker, org) => ({
      name,
      worker,
      org,
      uid: id(),
      attempts: 0,
      sessions: [],
    }),
    password(u, s) {
      u.digest = scryptSync(s, u.uid, 32).toString("hex");
    },
    verify: (u, s) =>
      typeof s === "string" &&
      s.length < 256 &&
      u.digest &&
      timingSafeEqual(scryptSync(s, u.uid, 32), Buffer.from(u.digest, "hex"))
        ? randomBytes(32).toString("hex")
        : null,
    valid: () => true,
    load: () => db,
    operation: (o, uid, k) => operations.get(uid + k),
    commit(next, u, k, response) {
      db = next;
      operations.set(u.uid + k, structuredClone(response));
    },
  };
  function account(name, password, worker) {
    const u = store.create(name, worker, org);
    store.password(u, password);
    store.save(u);
    return u;
  }
  const manager = account("manager.test", "Demo-Mgr-481!");
  const initial = offset(day, -40);
  function run(action, args, date = day) {
    return apply(db, manager, {
      version: db.version,
      date,
      project: db.projects[0]?.id,
      action,
      args,
    });
  }
  if (scenario !== "empty") {
    const terms = { standard: 480, day: 40000, extra: 6000, paid: true };
    run(
      "createProject",
      {
        ...terms,
        owner: "أبو حسين",
        name: "مجمع النخيل",
        contractor: "مقاول النخيل",
        label: "المقاول",
        currency: "د.ع",
        book: initial,
        options: ["advance", "leave", "correction"],
        rates: ["أساس", "عمود", "سقف", "عمود", "سقف"].map((unit, i) => ({
          unit,
          price: [100000, 30000, 120000, 35000, 130000][i],
        })),
      },
      initial,
    );
    if (scenario === "old")
      run(
        "opening",
        { lines: [{ cat: 0, qty: 33, price: 100000, full: 30 }] },
        offset(day, -30),
      );
    else {
      const job = run("createWorkBatch", {
        lines: [{ cat: 0, qty: 7 }],
        location: "المجمّع",
      }).jobs[0].id;
      run("receiveContractorPayment", {
        amount: 300000,
        lines: [{ job, value: 300000 }],
      });
    }
    const [maher, , , , taha] = ["ماهر", "رضوان", "بسّام", "أحمد", "طه"].map(
      (name) =>
        run(
          "createWorker",
          { ...terms, name, location: "المجمّع" },
          offset(day, -15),
        ).worker,
    );
    account("maher.test", "Demo-Worker-482!", maher);
    account("taha.test", "Demo-Worker-483!", taha);
    run("saveAttendanceBatch", {
      rows: [{ worker: taha, state: "نصف", location: "الورشة" }],
    });
    if (scenario === "maher") {
      for (let i = 0; i < 12; i++)
        run(
          "saveAttendanceBatch",
          {
            rows: [
              {
                worker: maher,
                state: i < 10 ? "كامل" : i === 10 ? "ساعات" : "إجازة مدفوعة",
                minutes: 360,
                overtime: i === 1 ? 120 : 0,
                confirmExtra: true,
              },
            ],
          },
          offset(day, i - 11),
        );
      for (const [type, amount] of [
        ["أجر", 300000],
        ["سلفة", 50000],
      ])
        run("postWorkerPayment", { worker: maher, type, amount });
      run("recordWorkerReturn", {
        worker: maher,
        type: "إرجاع",
        amount: 10000,
        confirm: true,
      });
    }
  }
  return (q) => {
    const job = queue.then(async () => {
      const saved = structuredClone({ db, users });
      try {
        return await serve(store, q);
      } catch (e) {
        db = saved.db;
        users = saved.users;
        return failure(e);
      }
    });
    queue = job.catch(() => {});
    return job;
  };
}
if (import.meta.main) {
  const call = demo(process.env.SCENARIO, process.env.DEMO_DATE);
  createServer(async (req, res) => {
    res.setHeader("Cache-Control", "no-store");
    res.setHeader("Content-Type", "application/json; charset=utf-8");
    try {
      if (req.method !== "POST" || req.url !== "/") throw Error();
      let body = "";
      req.setEncoding("utf8");
      for await (const part of req) {
        body += part;
        if (body.length > 1000000) throw Error();
      }
      res.end(JSON.stringify(await call(JSON.parse(body))));
    } catch {
      res.writeHead(400);
      res.end("{}");
    }
  }).listen(Number(process.env.PORT ?? 8787), "127.0.0.1", () =>
    console.log("Sijil DEMO • RAM only • loopback"),
  );
}
