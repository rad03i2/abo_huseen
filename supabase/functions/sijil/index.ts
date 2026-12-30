import { Buffer } from "node:buffer";
import postgres from "postgres";
import { serve, failure } from "./service.mjs";
import { check } from "./rules.mjs";
import { communicate, publishNotices } from "./communication.mjs";

import { deviceAction, dispatch } from "./push.mjs";
import { makeSender } from "./fcm.mjs";

declare const EdgeRuntime: { waitUntil: (task: Promise<void>) => void };
const credential = Deno.env.get("SIJIL_FCM_SERVICE_ACCOUNT");
let sender: ReturnType<typeof makeSender> | undefined;
let nextCheck = 0;
let verifiedUntil = 0;
function pushSender() {
  if (!credential) throw Error("FCM not configured");
  return sender ??= makeSender(credential, fetch, "sijil-abu-hussein");
}
// Fixed dry run. No user-provided destination or message, no real delivery.
async function validatePush() {
  if (!credential) return { push: "not-configured" };
  if (verifiedUntil > Date.now()) return { push: "validated" };
  try {
    const status = await pushSender()({
      validate_only: true,
      message: { topic: "sijil-configuration-check", data: { check: "1" } },
    });
    if (status === "validated") verifiedUntil = Date.now() + 300000;
    return { push: status };
  } catch {
    return { push: "configuration-unavailable" };
  }
}
// Run only after the ledger transaction commits. Writes wake the queue
// immediately. Other authenticated activity also picks up due retries.
async function flushPush() {
  try {
    if (!credential) return;
    const deliver = pushSender();
    // Only transient call failures need a wake-up before the next normal
    // queue sweep. Keep the bounded wait off the signaling response path.
    for (let round = 0; round < 3; round++) {
      let delay = 0;
      for (let batch = 0; batch < 5; batch++) {
        const size = await dispatch(pool, deliver, (s: number) => {
          delay = Math.max(delay, s);
        });
        if (size < 20) break;
      }
      if (!delay || round === 2) break;
      await new Promise(resolve => setTimeout(resolve, delay * 1000 + 150));
    }
  } catch {
    console.warn("Push delivery deferred");
  }
}

const env = (name: string) => {
  const value = Deno.env.get(name);
  if (!value) throw Error(name);
  return value;
};
const base = env("SUPABASE_URL") + "/auth/v1";
const service = env("SUPABASE_SERVICE_ROLE_KEY");
const pool = postgres(env("SUPABASE_DB_URL"), {
  prepare: false,
  max: 2,
  idle_timeout: 15,
  ssl: {
    rejectUnauthorized: true,
    ca: Deno.env.get("SIJIL_CA_PEM") || undefined,
  },
});
type Item = Record<string, any>;
async function auth(
  route: string,
  method: string,
  body?: Item,
  token?: string,
) {
  const r = await fetch(base + route, {
    method,
    headers: {
      "Content-Type": "application/json",
      apikey: service,
      Authorization: "Bearer " + (token ?? service),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (r.status >= 500 || r.status === 429) throw Error("auth unavailable");
  return r.ok ? await r.json() : null;
}
const tables: Record<string, string> = {
  projects: "projects",
  workers: "workers",
  entries: "ledger_entries",
  requests: "worker_requests",
  closures: "period_closures",
  audit: "audit_events",
};
const response = (data: unknown) =>
  Response.json(data, { headers: { "Cache-Control": "no-store" } });
Deno.serve(async (request) => {
  // Fragment stays on the device. A GET or preview never consumes an invitation.
  if (["GET", "HEAD"].includes(request.method) &&
      ["/sijil/open", "/functions/v1/sijil/open","/sijil/lead","/functions/v1/sijil/lead"].includes(new URL(request.url).pathname)) {
    return new Response(null, { status: 302, headers: {
      "Location": new URL(request.url).pathname.endsWith("/lead") ? "sijil-manager://login/" : "sijil-worker://login/",
      "Cache-Control": "no-store",
      "Referrer-Policy": "no-referrer",
    } });
  }
  if (request.method !== "POST") return new Response(null, { status: 405 });
  let provisioned: string | undefined;
  let notify = false;
  try {
    const text = await request.text();
    if (text.length > 1000000) return new Response(null, { status: 413 });
    const q = JSON.parse(text);
    const result = await pool.begin(async (sql) => {
      const before = new Map<string, string>();
      const membership = (r: Item) => ({
        ...r.security_state,
        uid: r.uid,
        name: r.username,
        org: r.org,
        worker: r.worker ?? undefined,
        disabled: r.disabled,
      });
      let version = 0;
      const store = {
        sessionId(token: string) {
          return JSON.parse(
            Buffer.from(token.split(".")[1], "base64url").toString("utf8"),
          ).session_id;
        },
        async find(name: string) {
          const [r] =
            await sql`select * from sijil.memberships where username=${name} for update`;
          if (r) return membership(r);
        },
        async invitee(digest: string) {
          // Lock and recheck before consuming. Two devices cannot use one invitation.
          const [r] = await sql`select * from sijil.memberships where (worker is not null or security_state ? 'supervisor')
            and (security_state->'qrInvite'->>'digest'=${digest}
              or security_state->'linkInvite'->>'digest'=${digest}) for update`;
          if (r) return membership(r);
        },
        async accounts(org: string) {
          return (
            await sql`select * from sijil.memberships where org=${org}`
          ).map(membership);
        },
        async save(user: Item) {
          const { uid, name, org, worker, disabled, ...state } = user;
          await sql`update sijil.memberships set username=${name},security_state=${sql.json(state)},disabled=${!!disabled} where uid=${uid} and org=${org}`;
        },
        async verify(u: Item, password: string, includeRefresh = false) {
          const [a] = await sql`select email from auth.users where id=${u.uid}`;
          if (!a || !password) return;
          const r = await auth("/token?grant_type=password", "POST", {
            email: a.email,
            password,
          });
          if (r?.user?.id === u.uid) {
            return includeRefresh ? { token: r.access_token, refreshToken: r.refresh_token } : r.access_token;
          }
        },
        async renew(u: Item, refreshToken: string) {
          const r = await auth("/token?grant_type=refresh_token", "POST", { refresh_token: refreshToken });
          if (r?.user?.id === u.uid) return { token: r.access_token, refreshToken: r.refresh_token };
        },
        async valid(u: Item, token: string) {
          return (await auth("/user", "GET", undefined, token))?.id === u.uid;
        },
        async password(u: Item, password: string) {
          check(
            await auth("/admin/users/" + u.uid, "PUT", { password }),
            "تعذّر تعيين كلمة المرور",
          );
        },
        async taken(name:string) {
          return (await sql`select 1 from sijil.memberships where username=${name}`).length > 0;
        },
        // Vault keeps reusable credentials separate from normal membership reads.
        async protect(user: Item, password:string) {
          if(user.secretRef){
            await sql`select vault.update_secret(${user.secretRef}::uuid,${password}::text)`;
            return user.secretRef;
          }
          const [r]=await sql`select vault.create_secret(${password}::text) as id`;
          return r.id;
        },
        async reveal(user: Item) {
          const [r]=await sql`select decrypted_secret as value from vault.decrypted_secrets where id=${user.secretRef}::uuid`;
          check(r?.value,"تعذر تحميل بيانات المشاركة");
          return r.value;
        },
        async create(name: string, worker: string | null, org: string, password?:string) {
          const email = crypto.randomUUID() + "@" + env("SIJIL_AUTH_DOMAIN");
          const created = await auth("/admin/users", "POST", {
            email,
            email_confirm: true,
            password: password ?? crypto.randomUUID() + crypto.randomUUID(),
          });
          check(created?.id, "تعذّر تفعيل الحساب");
          provisioned = created.id;
          const [r] =
            await sql`insert into sijil.memberships(uid,org,username,worker) values(${created.id},${org},${name},${worker}) returning *`;
          return membership(r);
        },
        async device(user: Item, session: string, action: string, args: Item) {
          check(credential || action === "pushDisable", "إرسال الإشعارات غير مفعّل بعد");
          return await deviceAction(sql, user, session, action, args);
        },
        async communication(user: Item, query: Item) {
          if (["directSend","chatSend","staffSend","pinRequest","pinSet"].includes(query.action) || ["start","join","leave"].includes(query.args?.mode)) notify = true;
          return await communicate(sql, user, query, service,{url:Deno.env.get("SIJIL_TURN_URL"),key:Deno.env.get("SIJIL_TURN_SECRET")});
        },
        async load(org: string) {
          const [row] =
            await sql`select version from sijil.organizations where id=${org} for update`;
          version = Number(row.version);
          const db: Item = { version };
          if (q.action === "version") return db;
          for (const [key, table] of Object.entries(tables)) {
            const records =
              await sql`select body from sijil.${sql(table)} where org=${org} order by (body->>'version')::bigint nulls last,body->>'created',(body->>'order')::int,id`;
            db[key] = records.map(({ body }) => {
              before.set(body.id, JSON.stringify(body));
              return body;
            });
          }
          return db;
        },
        async operation(org: string, uid: string, key: string) {
          const [r] =
            await sql`select fingerprint,result from sijil.operation_keys where org=${org} and actor=${uid} and key=${key}`;
          return r;
        },
        async commit(db: Item, user: Item, key: string, op: Item) {
          const delta: Item = {};
          for (const k of Object.keys(tables))
            delta[k] = db[k].filter(
              (r: Item) => before.get(r.id) !== JSON.stringify(r),
            );
          await sql`select sijil.post(${user.org},${user.uid},${version},${key},${op.fingerprint},${sql.json(op.result)},${sql.json(delta)})`;
          await publishNotices(sql,db,user,delta);
          notify = true;
        },
      };
      return await serve(store, q);
    });
    if (q.action === "pushVerify" && result?.validatePush === true) return response(await validatePush());
    if (credential && !result?.error && (notify || Date.now() >= nextCheck)) {
      nextCheck = Date.now() + 60000;
      const task = flushPush();
      if (typeof EdgeRuntime !== "undefined") EdgeRuntime.waitUntil(task);
    }
    return response(result);
  } catch (e) {
    if (provisioned) {
      // Resolve an ambiguous commit before compensating. Unlinked identities
      // have no membership, no session capability and no access through RLS.
      try {
        const [linked] =
          await pool`select 1 from sijil.memberships where uid=${provisioned}`;
        if (!linked) await auth("/admin/users/" + provisioned, "DELETE");
      } catch {
        /* leave unlinked for operator review */
      }
    }
    return response(failure(e));
  }
});
