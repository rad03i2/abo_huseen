import {accountChange, limitedAllowed, canManage, owner, target, shareLogin, provision} from "./accounts.mjs";
import { createHash, randomBytes } from "node:crypto";
import { apply, scope } from "./commands.mjs";
import { view } from "./view.mjs";
import { check, Invalid, num, one, str } from "./rules.mjs";
import { report } from "./statement.mjs";

const hash = (s) => createHash("sha256").update(s).digest("hex");
const secret = () => randomBytes(24).toString("base64url");
export const normalize = (s) => str(s, true).toLowerCase();
const wrong = "تحقق من اسم المستخدم وكلمة المرور";
export const expired = "انتهت الجلسة، سجّل الدخول مجدداً";
export function status(u) {
  return !u
    ? "لم يُفعّل"
    : u.disabled
      ? "موقوف"
      : !u.activation
        ? "نشط"
        : u.until <= Date.now()
          ? "انتهت صلاحية رمز الدخول"
          : "بانتظار أول دخول";
}
// The adapter serializes each transaction. Only authentication failures that
// consume a rate-limit attempt return normally instead of rolling back.
async function loginTokens(store, user, password) {
  const result = await store.verify(user, password, true);
  return typeof result === "string" ? { token: result } : result ?? {};
}
async function startSession(store, q, u, token, refreshToken) {
    u.sessions = [
      ...(u.sessions ?? []).slice(-4),
      {
        digest: hash(token),
        session: store.sessionId?.(token),
        expires: Date.now() + 8 * 3600000,
        ...(q.remember === true && refreshToken ? { refresh: hash(refreshToken), renewableUntil: Date.now() + 365 * 86400000 } : {}),
      },
    ];
    u.attempts = 0;
    await store.save(u);
    return { token, username: u.name, ...(q.remember === true && refreshToken ? { refreshToken } : {}) };
}

async function issueInvite(store, u, q, db) {
  check(canManage(u));
  const { worker, qr } = q.args;
  check(worker && typeof qr === "boolean");
  const account = target(db, u, q, await store.accounts(u.org));
  const x = account && await store.find(account.name);
  const w = db.workers.find(row => row.id === worker);
  check(w && !w.archived && x && x.org === u.org && x.worker === worker &&
    !x.disabled && !x.activation && x.secretRef && !x.supervisor,
    "أنشئ بيانات دخول نشطة للعامل أولاً");
  const code = randomBytes(24).toString("hex");
  const until = Date.now() + 30 * 60000;
  x[qr ? "qrInvite" : "linkInvite"] = { digest: hash(code), until };
  await store.save(x);
  return { code, until, username: x.name, phone: w.phone,
    ...(qr ? {} : { password: await store.reveal(x) }) };
}

async function redeemInvite(store, q, code) {
  const invalid = { error: "رمز الدخول غير صالح أو انتهت صلاحيته. اطلب رمزاً جديداً من المدير." };
  if (!["manager","worker"].includes(q.role) || typeof code !== "string" || !/^[a-f0-9]{48}$/.test(code))
    return invalid;
  const digest = hash(code);
  const x = await store.invitee(digest);
  if (!x || (q.role==="manager" ? (!x.supervisor || x.worker) : (!x.worker || x.supervisor)) || x.disabled || x.activation || !x.secretRef ||
      x.locked > Date.now()) return invalid;
  const key = x.qrInvite?.digest === digest ? "qrInvite" : "linkInvite";
  if ((x.supervisor && key!=="linkInvite") || x[key]?.digest !== digest || !(x[key].until > Date.now())) return invalid;
  const { token, refreshToken } = await loginTokens(store, x, await store.reveal(x));
  if (!token) return invalid;
  delete x[key];
  return startSession(store, q, x, token, refreshToken);
}

export async function serve(store, q) {
  check(q && typeof q === "object");
  const a = q.args ?? {},
    op = q.action;
  if (op === "loginInvite") return redeemInvite(store, q, a.code);
  if (op === "login" || op === "activate") {
    const name = normalize(a.username),
      u = await store.find(name);
    if (!u || u.disabled || u.locked > Date.now()) return { error: wrong };
    const fail = async () => {
      u.attempts ??= 0;
      if (++u.attempts >= 5) {
        u.locked = Date.now() + 600000;
        u.attempts = 0;
      }
      await store.save(u);
      return { error: wrong };
    };
    let token, refreshToken;
    if (q.role !== (u.worker ? "worker" : "manager") && u.activation)
      return { error: wrong };
    if (u.activation) {
      if (u.until <= Date.now() || hash(a.password) !== u.activation)
        return fail();
      if (op === "login") return { activate: true };
      check(
        a.next?.length >= 10 && a.next !== a.password,
        "اختر كلمة مختلفة من 10 أحرف على الأقل",
      );
      await store.password(u, a.next);
      delete u.activation;
      u.sessions = [];
      ({ token, refreshToken } = await loginTokens(store, u, a.next));
    } else {
      if (op !== "login") return fail();
      ({ token, refreshToken } = await loginTokens(store, u, a.password));
    }
    if (!token) return fail();
    if (q.role !== (u.worker ? "worker" : "manager"))
      return {
        error: u.worker ? "استخدم تطبيق العامل" : "استخدم تطبيق المدير",
      };
    return startSession(store, q, u, token, refreshToken);
  }
  const u = await store.find(normalize(q.username));
  if (op === "renew" || (op === "logout" && q.refreshToken)) {
    check(u && !u.disabled && !u.activation && typeof q.refreshToken === "string", expired);
    const digest = hash(q.refreshToken);
    const previous = (u.sessions ?? []).find((s) => s.refresh === digest || s.previousRefresh === digest);
    check(previous, expired);
    if (op === "logout") {
      u.sessions = u.sessions.filter((s) => s !== previous);
      await store.save(u);
      return {};
    }
    check(previous.renewableUntil > Date.now() && store.renew, expired);
    const tokens = await store.renew(u, q.refreshToken);
    check(tokens?.token && tokens.refreshToken && (!previous.session || store.sessionId?.(tokens.token) === previous.session), expired);
    Object.assign(previous, {
      digest: hash(tokens.token), session: store.sessionId?.(tokens.token),
      expires: Date.now() + 8 * 3600000,
      previousRefresh: digest, refresh: hash(tokens.refreshToken),
      renewableUntil: Date.now() + 365 * 86400000,
    });
    await store.save(u);
    return { token: tokens.token, refreshToken: tokens.refreshToken, username: u.name };
  }
  check(
    u &&
      !u.disabled &&
      !u.activation &&
      u.sessions.some(
        (s) => s.digest === hash(q.token ?? "") && s.expires > Date.now(),
      ) &&
      (await store.valid(u, q.token)),
    expired,
  );
  if (op === "logout" || op === "changePassword") {
    if (op === "changePassword") {
      check(a.next?.length >= 10 && (await store.verify(u, a.password)), wrong);
      await store.password(u, a.next);
      delete u.qrInvite;
      delete u.linkInvite;
      delete u.secretRef;
      u.sessions = [];
    } else u.sessions = u.sessions.filter((s) => s.digest !== hash(q.token));
    await store.save(u);
    return {};
  }
  if (op === "pushVerify") {
    owner(u);
    check(!u.worker && store.device, "للمدير فقط");
    return { validatePush: true };
  }
  if (["pushRegister", "pushDisable", "pushNotice"].includes(op)) {
    check(store.device && store.sessionId, "الإشعارات متاحة في النسخة السحابية");
    return await store.device(u, store.sessionId(q.token), op, a);
  }
  if (["directOpen","directList","directMessages","directSend","directCall","comm","chatTools","staffTools","chatSend","commRead","chatRead","chatNames","chatCall","chatGrant","chatMute","staffMute","chatTyping","staffTyping","staffCall","chatReact","chatMedia","staffComm","staffSend","staffRead","staffNames","staffReact","staffMedia","pinVerify","pinList","pinRequest","pinSet"].includes(op)) {
    check(store.communication,"المحادثة متاحة في النسخة السحابية");
    return await store.communication(u,q);
  }
  if(u.supervisor && u.grant==="limited")
    check(limitedAllowed(u,op==="preview"?q.command:op),"ليست لديك صلاحية لهذا الإجراء");
  const db = await store.load(u.org);
  if (op === "version") return { version: db.version };
  if(op==="supervisorInvite"){
    check(!a.worker && canManage(u,true));
    const targetUser=target(db,u,q,await store.accounts(u.org));
    const x=targetUser && await store.find(targetUser.name);
    check(x?.supervisor && x.org===u.org && x.uid===targetUser.uid && !x.disabled && !x.activation && x.secretRef);
    const code=randomBytes(24).toString("hex");
    x.linkInvite={digest:hash(code),until:Date.now()+30*60000};
    await store.save(x);
    return {code,username:x.name,password:await store.reveal(x),phone:x.phone};
  }
  if (op === "workerInvite") return issueInvite(store, u, q, db);
  if (op === "shareLogin") return shareLogin(store,u,q,db);
  if (u.supervisor) {
    check(canManage(u) || !["assign","createProject","archiveProject","settings"].includes(op),"للمدير الأساسي فقط");
    scope(db,u,q.project);
  }
  if (["read", "getMyStatement", "getContractSummary", "pdf"].includes(op)) {
    check(!u.worker || op !== "getContractSummary");
    let data;
    if (op === "pdf" && a.closure) {
      const { p } = scope(db, u, q.project);
      const version = db.closures.find(
        (v) => v.id === a.closure && v.project === p.id,
      );
      check(version?.agreement, "النسخة غير متاحة");
      data = view(
        {
          ...db,
          entries: version.snapshot,
          projects: [version.agreement],
          workers: version.roster,
          closures: [version],
        },
        u,
        { project: p.id, from: version.from, to: version.date },
        true,
      );
      data.issue = {
        version: version.version,
        old: !!version.reopened,
        date: version.created,
      };
    } else data = view(db, u, q, op === "pdf");
    if (op === "pdf") {
      check(!u.worker || !a.worker || a.worker === u.worker, "لا صلاحية");
      return {
        pdf: await report(data, u.worker ?? a.worker, a.compact === true),
      };
    }
    data.supervisor=!!u.supervisor;
    if(u.supervisor){data.grant=u.grant??"legacy";data.permissions=u.permissions??[];}
    data.display=u.display;
    data.photo=u.photo;
    if(u.worker && data.workers?.length) data.workers[0].photo=u.photo;
    if (!u.worker && (data.workers || store.protect)) {
      const accounts = await store.accounts(u.org);
      if(store.protect) data.others=[];
      if(canManage(u,true)) data.supervisors=accounts.filter(x=>x.supervisor && (!u.supervisor || (u.uid!==x.uid && x.sites?.every(id=>u.sites.includes(id))))).map(x=>({
        grant:x.grant??"legacy",permissions:x.permissions??[],
        name:x.display,username:x.name,phone:x.phone,disabled:x.disabled,sites:x.sites,
        shareable:!!x.secretRef,photo:x.photo
      }));
      for (const w of data.workers??[]) {
        const x = accounts.find((e) => e.worker === w.id);
        w.access = status(x);
        w.photo=x?.photo;
        if(!canManage(u)) continue;
        w.shareable=!!x?.secretRef;
        w.username = x?.name;
        w.issued = x?.issued;
      }
    }
    return data;
  }
  if (op === "preview") {
    check(
      !u.worker &&
        [
          "saveAttendanceBatch",
          "receiveContractorPayment",
          "allocateExistingReceipt",
          "refundContractorPayment",
          "postWorkerPayment",
          "recordWorkerReturn",
          "reviewRequest",
          "opening",
          "expandOpening",
          "adjust",
          "reverseEntry",
          "priceAttendance",
          "correctWork",
        ].includes(q.command),
    );
    const copy = structuredClone(db);
    const result = apply(copy, u, { ...q, action: q.command });
    const after = view(copy, u, {
      project: q.project,
      from: q.date,
      to: q.date,
    });
    if (["opening", "expandOpening"].includes(q.command))
      result.after = after.contract.balance;
    return result;
  }
  const key = str(q.key, true);
  const fingerprint = hash(
    JSON.stringify([
      op,
      q.project,
      q.date,
      q.version,
      { ...a, password: undefined },
    ]),
  );
  const previous = await store.operation(u.org, u.uid, key);
  if (previous) {
    check(
      previous.fingerprint === fingerprint,
      "مفتاح العملية مستخدم لمحتوى مختلف",
    );
    return previous.result;
  }
  if (["portrait","newSupervisor","setGrant","issueWorker","setAccess"].includes(op)) {
    check(db.version===q.version,"تغيّرت البيانات، حدّث وحاول مجدداً");
    const {p}=scope(db,u,q.project);
    check(p?.id===q.project || (!p&&!q.project));
    const result=await accountChange(store,u,q,db);
    await store.commit(db,u,key,{fingerprint,result});
    return result;
  }
  if (
    ["createWorkerAccess", "reissueActivation", "disableAccess"].includes(op)
  ) {
    owner(u);
    check(db.version === q.version);
    const { p } = scope(db, u, q.project);
    const w = db.workers.find(
      (w) => w.id === a.worker && p.members.includes(w.id),
    );
    check(w);
    let x = (await store.accounts(u.org)).find((e) => e.worker === w.id);
    if (x) check(await store.verify(u, a.password), wrong);
    const name =
      x && op === "disableAccess" ? x.name : normalize(a.username ?? x?.name);
    if (x && name !== x.name) {
      check(!(await store.find(name)), "اسم المستخدم غير متاح");
      x.name = name;
    }
    check(
      /^[a-z0-9_.-]{3,50}$/.test(name),
      "استخدم حروفاً لاتينية وأرقاماً للاسم",
    );
    if (!x) {
      check(
        op === "createWorkerAccess" && !(await store.find(name)),
        "اسم المستخدم غير متاح",
      );
      x = await store.create(name, w.id, u.org);
    } else
      check(op !== "createWorkerAccess", "الدخول موجود، استخدم إعادة الإصدار");
    delete x.qrInvite;
    delete x.linkInvite;
    delete x.secretRef;
    const temporary = secret(),
      until = Date.now() + num(a.hours ?? 24, 1, 168) * 3600000;
    Object.assign(x, {
      sessions: [],
      activation: hash(temporary),
      issued: new Date().toISOString(),
      until,
      disabled: op === "disableAccess",
      attempts: 0,
      locked: 0,
    });
    await store.save(x);
    db.audit.push({
      id: crypto.randomUUID(),
      version: ++db.version,
      actor: u.name,
      project: p.id,
      created: x.issued,
      date: q.date,
      action: op,
      worker: w.id,
    });
    const result = { username: name, until, version: db.version };
    await store.commit(db, u, key, { fingerprint, result });
    return x.disabled ? result : { ...result, temporary };
  }
  if(store.protect) check(op!=="assign","لكل موقع فريق مستقل");
  const result = apply(db, u, q);
  if(u.supervisor && op==="createProject" && result.project){
    u.sites=[...new Set([...u.sites,result.project])];
    await store.save(u);
  }
  await store.commit(db, u, key, { fingerprint, result });
  // Insert after the worker FK exists, still inside the same Postgres transaction.
  if(op==="createWorker" && store.protect)
    await provision(store,u.org,db.workers.find(w=>w.id===result.worker));
  return result;
}
export function failure(e) {
  return {
    error:
      e instanceof Invalid
        ? e.message
        : "تعذّر إكمال العملية، راجع البيانات وحاول مجدداً",
  };
}
