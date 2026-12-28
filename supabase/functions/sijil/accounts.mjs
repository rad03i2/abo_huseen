import { randomInt } from "node:crypto";
import { check, str, today } from "./rules.mjs";
import { scope } from "./commands.mjs";

const common = {
  احمد: "ahmed",
  محمد: "mohammed",
  محمود: "mahmoud",
  علي: "ali",
  حسين: "hussein",
  حسن: "hassan",
  عمر: "omar",
  رضوان: "radwan",
  بسام: "bassam",
  طه: "taha",
  ماهر: "maher",
  عبدالله: "abdullah",
  عبدالرحمن: "abdulrahman",
  مصطفى: "mustafa",
  كريم: "karim",
  سجاد: "sajjad",
  كرار: "karrar",
  حيدر: "haider",
  قاسم: "qasim",
  عباس: "abbas",
  زيد: "zaid",
  حامد: "hamed",
  سامر: "samer",
  عامر: "amer",
  ابراهيم: "ibrahim",
  ياسر: "yasser",
  خالد: "khalid",
  يوسف: "yousif",
  مريم: "maryam",
  حنان: "hanan",
  زينب: "zainab",
  فاطمة: "fatima",
  نور: "noor",
  مهدي: "mahdi",
  مرتضى: "murtadha",
  حمزة: "hamza",
  رعد: "raad",
  سعد: "saad",
  سلام: "salam",
  سالم: "salem",
  وائل: "wael",
};
const arabic = Object.fromEntries(
  Array.from("ابتثجحخدذرزسشصضطظعغفقكلمنهويىةؤئپچگڤ").map((v, i) => [
    v,
    "a b t th j h kh d th r z s sh s d t z a gh f q k l m n h w y a a o i p ch g v".split(
      " ",
    )[i],
  ]),
);
export function firstName(name) {
  const first = str(name, true)
    .split(/\s+/)[0]
    .normalize("NFKD")
    .replace(/[ـ\p{M}]/gu, "")
    .toLowerCase();
  const latin = Object.hasOwn(common, first)
    ? common[first]
    : Array.from(first, (c) => arabic[c] ?? c)
        .join("")
        .replace(/[^a-z]/g, "");
  return (latin || "worker").slice(0, 36);
}
export async function freeName(store, name) {
  const root = firstName(name);
  for (let n = 0; n < 702; n++) {
    let suffix = "";
    for (let i = n; i > 0; i = Math.floor((i - 1) / 26))
      suffix = String.fromCharCode(97 + ((i - 1) % 26)) + suffix;
    if (!(await store.taken(root + suffix))) return root + suffix;
  }
  check(false, "تعذّر تخصيص اسم دخول");
}
export function generated() {
  const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789";
  for (;;) {
    const s = Array.from(
      { length: 10 },
      () => alphabet[randomInt(alphabet.length)],
    ).join("");
    if (/[A-Z]/.test(s) && /[a-z]/.test(s) && /[0-9]/.test(s)) return s;
  }
}
export function owner(u) {
  check(!u.worker && !u.supervisor, "للمدير الأساسي فقط");
}
const grants = {
  attendance:["saveAttendanceBatch","priceAttendance","calendar"],
  payments:["postWorkerPayment","recordWorkerReturn","reviewRequest"],
  workers:["createWorker","editWorker","archiveWorker","setTerms","setAllowance"],
  work:["setRates","createWorkBatch","priceWork","correctWork"],
  ledger:["receiveContractorPayment","allocateExistingReceipt","undoAllocation","refundContractorPayment","adjust","reverseEntry","opening","expandOpening","closePeriod","reopen"],
};
export function limitedAllowed(u,op) {
  return ["read","version","getMyStatement","getContractSummary","pdf","portrait"].includes(op) ||
    (u.permissions??[]).some(g=>grants[g]?.includes(op));
}
function permissions(a) {
  if(a.grant!=="limited")return [];
  check(Array.isArray(a.permissions)&&a.permissions.every(g=>Object.hasOwn(grants,g)),"راجع الصلاحيات");
  return [...new Set(a.permissions)];
}
export function canManage(u, supervisors=false) {
  return !u.worker && (!u.supervisor || u.grant==="full" || (!supervisors && u.grant==="team"));
}
export function target(db, u, q, accounts) {
  check(canManage(u,!q.args?.worker),"لا صلاحية لإدارة الحساب");
  const a = q.args ?? {};
  if (a.worker) {
    const { p } = scope(db, u, q.project);
    check(p?.members.includes(a.worker), "العامل غير مرتبط بالموقع");
    return accounts.find((x) => x.worker === a.worker);
  }
  check(typeof a.username === "string" && a.username.length > 0);
  const x=accounts.find((x) => x.supervisor && x.name === a.username);
  if(u.supervisor) check(x && x.uid!==u.uid && x.sites?.every(id=>u.sites.includes(id)), "لا صلاحية لهذا المشرف");
  return x;
}
export async function provision(store, org, w, existing) {
  const pwd = generated();
  const user =
    existing ??
    (await store.create(await freeName(store, w.name), w.id, org, pwd));
  if (existing) await store.password(user, pwd);
  await saveLogin(store, user, pwd);
}
async function saveLogin(store, user, pwd) {
  user.secretRef = await store.protect(user, pwd);
  Object.assign(user, {
    sessions: [],
    disabled: false,
    issued: new Date().toISOString(),
    attempts: 0,
    locked: 0,
  });
  delete user.qrInvite;
  delete user.linkInvite;
  delete user.activation;
  delete user.until;
  await store.save(user);
}
export async function shareLogin(store, u, q, db) {
  const x = target(db, u, q, await store.accounts(u.org));
  check(
    x?.secretRef && !x.disabled && !x.activation,
    "لا توجد بيانات دخول قابلة للمشاركة",
  );
  // Never include the secret in ordinary reads, the audit trail or operation_keys.
  return {
    username: x.name,
    password: await store.reveal(x),
    worker: x.worker,
    phone: x.worker
      ? db.workers.find((w) => w.id === x.worker)?.phone
      : x.phone,
  };
}
export async function accountChange(store, u, q, db) {
  const a = q.args ?? {};
  let worker;
  if (q.action === "portrait") {
    const pic = a.photo;
    check(
      typeof pic === "string" &&
        (!pic ||
          (pic.length <= 32768 && /^\/9j\/[A-Za-z0-9+/]+={0,2}$/.test(pic))),
      "اختر صورة أصغر",
    );
    u.photo = pic;
    await store.save(u);
  } else {
    check(canManage(u,!a.worker || ["newSupervisor","setGrant"].includes(q.action)), "لا صلاحية لإدارة الحساب");
    if (q.action === "newSupervisor") {
      const name = str(a.username, true).toLowerCase(),
        display = str(a.display, true);
      check(
        /^[a-z0-9_.-]{3,50}$/.test(name) && !(await store.taken(name)),
        "اختر اسم مستخدم لاتيني متاحاً من 3 إلى 50 حرفاً",
      );
      check(
        typeof a.password === "string" &&
          a.password.trim().length >= 10 &&
          a.password.length <= 64,
        "أدخل كلمة مرور من 10 إلى 64 حرفاً",
      );
      const sites = a.sites;
      check(
        Array.isArray(sites) &&
          sites.length > 0 &&
          sites.every((id) => (!u.supervisor || u.sites.includes(id)) && db.projects.some((p) => p.id === id)),
        "اختر موقع عمل واحداً على الأقل",
      );
      const selected=permissions(a);
      const x = await store.create(name, null, u.org, a.password);
      Object.assign(x, {
        display,
        supervisor: true, permissions:selected,
        grant: ["full","team","limited"].includes(a.grant) ? a.grant : "legacy",
        sites: [...new Set(sites)],
        phone: str(a.phone),
      });
      await saveLogin(store, x, a.password);
    } else {
      const x = target(db, u, q, await store.accounts(u.org));
      worker = a.worker;
      if(q.action==="setGrant"){
        check(!worker && x?.supervisor && x.uid!==u.uid && ["full","team","limited"].includes(a.grant),"راجع الصلاحيات");
        x.permissions=permissions(a);
        x.grant=a.grant;
        delete x.linkInvite;
        x.sessions=[];
        await store.save(x);
      } else if (q.action === "issueWorker") {
        check(worker);
        const w = db.workers.find((w) => w.id === worker);
        check(w && !w.archived);
        await provision(store, u.org, w, x);
      } else {
        check(
          q.action === "setAccess" &&
            x &&
            typeof a.enabled === "boolean" &&
            x.disabled === a.enabled,
          "راجع حالة الحساب",
        );
        delete x.qrInvite;
        delete x.linkInvite;
        x.disabled = !a.enabled;
        x.sessions = [];
        await store.save(x);
      }
    }
  }
  db.audit.push({
    id: crypto.randomUUID(),
    version: ++db.version,
    actor: u.name,
    project: q.project,
    created: new Date().toISOString(),
    date: today(),
    action: q.action,
    ...(worker ? { worker } : {}),
    ...(q.action === "setAccess" ? { enabled: a.enabled } : {}),
  });
  return { version: db.version };
}
