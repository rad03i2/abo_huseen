import { demo } from "../tools/demo_server/main.mjs";
import { today, offset } from "../supabase/functions/sijil/rules.mjs";
const role = process.argv[2];
const manager = role === "manager";
Date.now = () => Date.parse("2026-12-19T15:00:00Z");
const go = demo(manager ? "default" : "maher");
const token = await go({
  action: "login",
  role,
  args: manager
    ? { username: "manager.test", password: "Demo-Mgr-481!" }
    : { username: "maher.test", password: "Demo-Worker-482!" },
});
process.stdout.write(
  JSON.stringify(
    await go({
      ...token,
      action: "read",
      from: manager ? today() : offset(today(), -14),
    }),
  ),
);
