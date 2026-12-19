import { PGlite } from "@electric-sql/pglite";
import { readFile } from "node:fs/promises";
import test from "node:test";
import assert from "node:assert/strict";
import { blank, apply } from "../supabase/functions/sijil/commands.mjs";
import { id, today } from "../supabase/functions/sijil/rules.mjs";

test("migration, tenant boundaries, RLS, unique day, atomic version and private transaction", async () => {
  const sql = new PGlite();
  try {
    await sql.exec(
      "create role anon; create role authenticated; create schema auth; create table auth.users(id uuid primary key);",
    );
    await sql.exec(
      await readFile("supabase/migrations/20261201000000_sijil.sql", "utf8"),
    );
    await sql.exec(`create function auth.uid() returns uuid language sql as $$select null::uuid$$;
 create function auth.jwt() returns jsonb language sql as $$select '{}'::jsonb$$;`);
    await sql.exec(
      await readFile("supabase/migrations/20261201000001_changes.sql", "utf8"),
    );
    const org = id(),
      other = id(),
      actor = id(),
      otherActor = id(),
      otherWorker = id();
    await sql.exec(`insert into auth.users values ('${actor}'),('${otherActor}');
 insert into sijil.organizations values ('${org}','أ'),('${other}','ب');
 insert into sijil.memberships(uid,org,username) values ('${actor}','${org}','first'),('${otherActor}','${other}','second');
 insert into sijil.workers values ('${other}','${otherWorker}','{}');`);
    const db = blank(),
      date = today(),
      user = { name: "first" };
    const post = async (v, delta, uid = actor) =>
      sql.query("select sijil.post($1,$2,$3,$4,$5,$6,$7)", [
        org,
        uid,
        v,
        id(),
        "test",
        {},
        delta,
      ]);
    const command = async (action, args) => {
      const version = db.version;
      const r = apply(db, user, {
        action,
        args,
        date,
        project: db.projects[0]?.id,
        version,
      });
      await post(version, { ...db, audit: db.audit.slice(-1) });
      return r;
    };
    await command("createProject", {
      name: "سجل",
      owner: "مدير",
      contractor: "طرف",
      currency: "د.ع",
      label: "المقاول",
      standard: 480,
      book: date,
      rates: ["أساس", "عمود", "سقف", "عمود", "سقف"].map((unit) => ({
        unit,
        price: 100000,
      })),
    });
    const { worker } = await command("createWorker", {
      name: "عامل",
      day: 40000,
      standard: 480,
    });
    await command("saveAttendanceBatch", { rows: [{ worker, state: "كامل" }] });
    await assert.rejects(
      post(3, { ...db, audit: [], entries: [{ ...db.entries[0], id: id() }] }),
      /one_day/,
    );
    await assert.rejects(
      post(3, {
        ...db,
        audit: [],
        projects: [{ ...db.projects[0], members: [otherWorker] }],
      }),
      /foreign key/,
    );
    await assert.rejects(post(3, db, otherActor), /no rows/);
    await assert.rejects(post(1, db), /version conflict/);
    const job = (
      await command("createWorkBatch", { lines: [{ cat: 0, qty: 7 }] })
    ).jobs[0].id;
    await command("receiveContractorPayment", {
      amount: 300000,
      lines: [{ job, value: 300000 }],
    });
    assert.equal(
      (
        await sql.query(
          "select sum(amount)::int n from sijil.ledger_entries where worker is null",
        )
      ).rows[0].n,
      400000,
    );
    await sql.exec("set role authenticated");
    await assert.rejects(
      sql.query("select * from sijil.memberships"),
      /permission denied/,
    );
    await sql.exec("set role anon");
    await assert.rejects(
      sql.query("select * from sijil.ledger_entries"),
      /permission denied/,
    );
  } finally {
    await sql.close();
  }
});
