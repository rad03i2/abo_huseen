import test from "node:test";
import assert from "node:assert/strict";
import { randomUUID as id, generateKeyPairSync } from "node:crypto";
import { readFile } from "node:fs/promises";
import { PGlite } from "@electric-sql/pglite";
import {
  deviceAction,
  dispatch,
  envelope,
} from "../supabase/functions/sijil/push.mjs";
import { communicate } from "../supabase/functions/sijil/communication.mjs";
import { makeSender } from "../supabase/functions/sijil/fcm.mjs";
import { serve } from "../supabase/functions/sijil/service.mjs";

test("non-chat alerts keep private system notifications for both apps", async () => {
  for (const manager of [true, false]) {
    const row = {
      manager,
      kind: "payment",
      binding: id(),
      notice: 17,
      token: id(),
      title: "secret sender",
      body: "secret body",
      amount: 81234,
    };
    const { message } = envelope(row);
    assert.equal(message.android.priority, "HIGH");
    assert.equal(
      message.android.restricted_package_name,
      manager ? "iq.sijil.manager" : "iq.sijil.worker",
    );
    assert.deepEqual(message.data, { binding: row.binding, seq: "17" });
    assert.deepEqual(message.notification, {
      title: "إشعار جديد من سِجلّ",
      body: "افتح التطبيق للاطلاع على التفاصيل",
    });
    assert.equal(message.android.notification.channel_id, "sijil_updates_v3");
    assert.equal(message.android.notification.visibility, "PRIVATE");
    assert.equal(message.android.notification.sound, "notification");
    assert.equal(message.android.notification.tag, "sijil-17");
    assert.equal(
      message.android.notification.tag,
      envelope(row).message.android.notification.tag,
    );
    assert.notEqual(
      message.android.notification.tag,
      envelope({ ...row, notice: 18 }).message.android.notification.tag,
    );
    assert.doesNotMatch(JSON.stringify(message), /secret|:81234/);
  }
});

test("device actions require an authenticated unexpired session", async () => {
  const user = { name: "test", uid: id(), sessions: [], attempts: 0 };
  const session = id();
  const calls = [];
  const store = {
    find: async () => user,
    verify: async () => "valid",
    save: async () => {},
    valid: async () => true,
    sessionId: () => session,
    device: async (u, s) => calls.push([u.uid, s]),
  };
  const q = {
    username: "test",
    args: { session: id(), recipient: id() },
    action: "pushRegister",
  };
  await assert.rejects(serve(store, { ...q, token: "wrong" }), /انتهت الجلسة/);
  await serve(store, {
    action: "login",
    role: "manager",
    args: { username: "test", password: "test" },
  });
  assert.deepEqual(
    await serve(store, { ...q, token: "valid", action: "pushVerify" }),
    { validatePush: true },
  );
  user.worker = id();
  await assert.rejects(
    serve(store, { ...q, token: "valid", action: "pushVerify" }),
    /للمدير/,
  );
  delete user.worker;
  await serve(store, { ...q, token: "valid" });
  await serve(store, { ...q, token: "valid", action: "logout" });
  await assert.rejects(
    serve(store, { ...q, token: "valid", action: "pushNotice" }),
    /انتهت الجلسة/,
  );
  assert.deepEqual(calls, [[user.uid, session]]);
});

test("two-way chat previews, transactional delivery, account isolation, rotation, retry and revocation", async () => {
  const db = new PGlite();
  const sql = async (parts, ...params) =>
    (
      await db.query(
        parts.map((p, i) => (i ? "$" + i + p : p)).join(""),
        params.map((p) => (Array.isArray(p) ? "{" + p.join(",") + "}" : p)),
      )
    ).rows;
  try {
    await db.exec(
      "create role anon;create role authenticated;create schema auth;create table auth.users(id uuid primary key); create function auth.uid() returns uuid language sql as $$select null::uuid$$; create function auth.jwt() returns jsonb language sql as $$select null::jsonb$$;",
    );
    for (const name of [
      "20261201000000_sijil",
      "20261201000001_changes",
      "20261220000003_communication",
      "20261223172927_fcm_outbox",
      "20261228000001_chat_access",
      "20261229000001_call_grants","20261229000002_meetings","20261230000001_group_tools","20261230000002_private",
    ])
      await db.exec(
        await readFile("supabase/migrations/" + name + ".sql", "utf8"),
      );
    const org = id(),
      project = id(),
      worker = id(),
      alice = { org, uid: id(), worker },
      bob = { org, uid: id() },
      sa = id(),
      sb = id();
    await sql`insert into sijil.organizations values(${org},'test')`;
    await sql`insert into sijil.projects values(${org},${project},'{"owner":"المدير"}')`;
    await sql`insert into sijil.workers values(${org},${worker},'{"name":"ماهر"}')`;
    await sql`insert into sijil.assignments values(${org},${project},${worker})`;
    for (const [u, s] of [
      [alice, sa],
      [bob, sb],
    ]) {
      await sql`insert into auth.users values(${u.uid})`;
      await sql`insert into sijil.memberships(uid,org,username,worker,security_state) values(
        ${u.uid},${org},${u.uid},${u.worker ?? null},${JSON.stringify({ sessions: [{ session: s, expires: Date.now() + 3600000 }] })}::jsonb)`;
    }
    const register = (u, s, token) =>
      deviceAction(sql, u, s, "pushRegister", { token });
    const add = async (u) =>
      Number(
        (
          await sql`insert into sijil.inbox(org,project,recipient,kind,title,body)
      values(${org},${project},${u.uid},'payment','دفعة','private') returning seq`
        )[0].seq,
      );
    const count = async () =>
      Number((await sql`select count(*) as n from sijil.push_jobs`)[0].n);
    const due = () => sql`update sijil.push_jobs set due=now()`;
    const { binding } = await register(alice, sa, id());
    const managerDevice = await register(bob, sb, id());
    for (const [from, to, session, device, sender, pkg] of [
      [bob, alice, sa, binding, "المدير", "worker"],
      [alice, bob, sb, managerDevice.binding, "ماهر", "manager"],
    ]) {
      const message = "موعد العمل غداً " + "س".repeat(510) + "📌";
      await communicate(sql, from, {
        project,
        action: "chatSend",
        args: { key: id(), message },
      });
      const sent = [];
      await dispatch(sql, async ({ message }) => {
        sent.push(message);
        return "sent";
      });
      assert.equal(sent.length, 1);
      const [push] = sent;
      assert.equal(push.notification, undefined);
      assert.equal(push.android.notification, undefined);
      assert.equal(push.android.priority, "HIGH");
      assert.equal(push.android.restricted_package_name, "iq.sijil." + pkg);
      assert.match(push.data.seq, /^[1-9]\d*$/);
      assert.deepEqual(push.data, { binding: device, seq: push.data.seq });
      assert(!JSON.stringify(push).includes(sender));
      assert(!JSON.stringify(push).includes("موعد العمل"));
      const args = { binding: device, seq: Number(push.data.seq) };
      const preview = await deviceAction(sql, to, session, "pushNotice", args);
      const detailed=await deviceAction(sql,to,session,"pushNotice",{...args,roomContext:true});
      assert.equal(detailed.notice.kind,"chat");
      assert.ok(detailed.notice.chatSeq>0);
      assert.equal(detailed.notice.staff,false);
      assert.deepEqual(preview.notice, {
        title: sender + " • رسالة جديدة",
        body: message,
      });
      assert.equal(
        (await deviceAction(sql, from, session, "pushNotice", args)).notice,
        null,
      );
      await sql`update sijil.inbox set read_at=now() where seq=${args.seq}`;
      assert.equal(
        (await deviceAction(sql, to, session, "pushNotice", args)).notice,
        null,
      );
    }
    const meeting=await communicate(sql,bob,{action:'chatCall',project,args:{mode:'join'}});
    const calls=[];
    await dispatch(sql, async()=> "retry");
    const [pending] = await sql`select extract(epoch from due-now())::float8 as wait from sijil.push_jobs`;
    assert.ok(pending.wait > 0 && pending.wait <= 15, "retry while still ringing");
    await due();
    await dispatch(sql,async ({message})=>{calls.push(message);return 'sent';});
    assert.equal(calls.length,1);
    assert.deepEqual(Object.keys(calls[0].data).sort(),['binding','seq']);
    assert.equal(calls[0].notification,undefined);
    assert.equal(calls[0].android.ttl,'40s');
    const arg={binding,seq:Number(calls[0].data.seq)};
    const incoming=await deviceAction(sql,alice,sa,'pushNotice',arg);
    assert.equal(incoming.notice.meeting,meeting.meeting);
    assert.equal((await deviceAction(sql,bob,sb,'pushNotice',arg)).notice,null);
    await communicate(sql,bob,{action:'chatCall',project,args:{mode:'leave',endpoint:meeting.endpoint}});
    assert.equal((await deviceAction(sql,alice,sa,'pushNotice',arg)).notice,null);
    await dispatch(sql,async ({message})=>{calls.push(message);return 'sent';});
    assert.equal(calls.length,2);
    const stop=await deviceAction(sql,alice,sa,'pushNotice',{binding,seq:Number(calls[1].data.seq)});
    assert.equal(stop.notice.kind,'callEnd');
    assert.equal(stop.notice.meeting,meeting.meeting);
    const {direct}=await communicate(sql,bob,{action:"directOpen",project,args:{worker}});
    await communicate(sql,bob,{action:"directSend",project,args:{direct,key:id(),message:"رسالة فردية"}});
    const privateEvents=[];
    const flushPrivate=async()=>dispatch(sql,async({message})=>{privateEvents.push(message);return "sent";});
    await flushPrivate();
    assert.equal(privateEvents.length,1);
    assert(!JSON.stringify(privateEvents).includes(direct));
    assert(!JSON.stringify(privateEvents).includes("رسالة فردية"));
    const privateArgs={binding,roomContext:true,seq:Number(privateEvents[0].data.seq)};
    assert.equal((await deviceAction(sql,alice,sa,"pushNotice",privateArgs)).notice,null);
    privateArgs.privateCapable=true;
    const one=await deviceAction(sql,alice,sa,"pushNotice",privateArgs);
    assert.equal(one.notice.direct,direct);
    assert.equal(one.notice.body,"رسالة فردية");
    await sql`update sijil.memberships set disabled=true where uid=${bob.uid}`;
    assert.equal((await deviceAction(sql,alice,sa,"pushNotice",privateArgs)).notice,null);
    await sql`update sijil.memberships set disabled=false where uid=${bob.uid}`;
    await register(bob, sb, id());
    const dcall=await communicate(sql,bob,{action:"directCall",project,args:{mode:"start",key:id(),direct}});
    await flushPrivate();
    assert.equal(privateEvents.length,2);
    assert.equal(privateEvents[1].android.ttl,"40s");
    const incomingPrivate={...privateArgs,seq:Number(privateEvents[1].data.seq)};
    const directRing=await deviceAction(sql,alice,sa,"pushNotice",incomingPrivate);
    assert.equal(directRing.notice.meeting,dcall.meeting);
    assert.equal(directRing.notice.direct,direct);
    await communicate(sql,bob,{action:"directCall",project,args:{direct,mode:"leave",endpoint:dcall.endpoint}});
    await flushPrivate();
    assert.equal((await deviceAction(sql,alice,sa,"pushNotice",incomingPrivate)).notice,null);
    await db.exec("begin");
    await add(alice);
    await db.exec("rollback");
    assert.equal(await count(), 0);
    const seq = await add(alice);
    const rotated = id();
    assert.equal((await register(alice, sa, rotated)).binding, binding);
    const received = [];
    const send = async ({ message }) => {
      received.push(message);
      return "sent";
    };
    await dispatch(sql, send);
    await dispatch(sql, send);
    assert.equal(received.length, 1);
    assert.equal(received[0].token, rotated);
    assert.equal(received[0].android.notification.tag, "sijil-" + seq);
    assert.equal(
      received[0].android.restricted_package_name,
      "iq.sijil.worker",
    );
    assert.deepEqual(received[0].data, { binding, seq: String(seq) });
    assert(!JSON.stringify(received).includes("private"));
    assert.equal(
      (await deviceAction(sql, bob, sb, "pushNotice", { binding, seq })).notice,
      null,
    );
    assert.equal(
      (await deviceAction(sql, alice, sa, "pushNotice", { binding, seq }))
        .notice.body,
      "private",
    );
    const managerSeq = await add(bob);
    await dispatch(sql, () => {
      throw Error("timeout");
    });
    assert.equal(await count(), 1);
    await dispatch(sql, send);
    assert.equal(received.length, 1);
    await due();
    await dispatch(sql, send);
    assert.equal(received[1].android.notification.tag, "sijil-" + managerSeq);
    assert.equal(
      received[1].android.restricted_package_name,
      "iq.sijil.manager",
    );
    await add(alice);
    await sql`update sijil.inbox set read_at=now()`;
    await dispatch(sql, send);
    await add(alice);
    await sql`delete from sijil.assignments`;
    await dispatch(sql, send);
    assert.equal(received.length, 2);
    await add(alice);
    await sql`update sijil.memberships set security_state='{"sessions":[]}' where uid=${alice.uid}`;
    assert.equal(await count(), 0);
    await add(bob);
    await dispatch(sql, async () => "unregistered");
    await add(bob);
    assert.equal(await count(), 0);
    await register(bob, sb, id());
    await add(bob);
    await deviceAction(sql, bob, sb, "pushDisable", {});
    assert.equal(await count(), 0);
    await db.exec("set role authenticated");
    await assert.rejects(
      db.query("select * from sijil.push_devices"),
      /permission denied/,
    );
  } finally {
    await db.close();
  }
});

test("mock HTTP v1 uses cached OAuth, retries outages, drops only explicitly invalid devices", async () => {
  const { privateKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
  const conf = {
    project_id: "demo-sijil",
    client_email: "test@demo-sijil.iam.gserviceaccount.com",
    type: "service_account",
    private_key: privateKey.export({ type: "pkcs8", format: "pem" }),
  };
  const statuses = [200, 503, 404, 401, 200];
  let auth = 0;
  const sender = makeSender(JSON.stringify(conf), async (url, o) => {
    if (url === "https://oauth2.googleapis.com/token") {
      ++auth;
      return Response.json({ access_token: "mock", expires_in: 3600 });
    }
    assert.equal(
      url,
      "https://fcm.googleapis.com/v1/projects/demo-sijil/messages:send",
    );
    assert.equal(o.headers.Authorization, "Bearer mock");
    const status = statuses.shift();
    return Response.json(
      status === 200
        ? { name: "ok" }
        : { error: { details: [{ errorCode: "UNREGISTERED" }] } },
      { status },
    );
  });
  for (const state of ["sent", "retry", "unregistered", "retry", "sent"])
    assert.equal(await sender({}), state);
  assert.equal(auth, 2);
  assert.throws(
    () => makeSender(JSON.stringify(conf), fetch, "wrong-project"),
    /Invalid FCM/,
  );
  statuses.push(200);
  assert.equal(await sender({ validate_only: true }), "validated");
});
