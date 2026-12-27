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
export function target(db, u, q, accounts) {
  owner(u);
  const a = q.args ?? {};
  if (a.worker) {
    const { p } = scope(db, u, q.project);
    check(p?.members.includes(a.worker), "العامل غير مرتبط بالموقع");
    return accounts.find((x) => x.worker === a.worker);
  }
  check(typeof a.username === "string" && a.username.length > 0);
  return accounts.find((x) => x.supervisor && x.name === a.username);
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
  owner(u);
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
    owner(u);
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
          sites.every((id) => db.projects.some((p) => p.id === id)),
        "اختر موقع عمل واحداً على الأقل",
      );
      const x = await store.create(name, null, u.org, a.password);
      Object.assign(x, {
        display,
        supervisor: true,
        sites: [...new Set(sites)],
        phone: str(a.phone),
      });
      await saveLogin(store, x, a.password);
    } else {
      const x = target(db, u, q, await store.accounts(u.org));
      worker = a.worker;
      if (q.action === "issueWorker") {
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
