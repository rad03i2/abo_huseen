import test from "node:test";
import assert from "node:assert/strict";
import { serve, failure } from "../supabase/functions/sijil/service.mjs";
const call = (store, q) => serve(store, q).catch(failure);
test("persistent sessions use revocable refresh tokens without storing the password", async () => {
  let serial = 0;
  const user = { name: "worker.test", worker: "worker", uid:"uid", sessions:[], attempts:0 };
  const store = {
    find: async (name) => name === user.name ? user : undefined,
    save: async () => {},
    verify: async (_, password, includeRefresh) => password === "test-password" && includeRefresh ? { token: "access-1", refreshToken:"refresh-1" } : null,
    sessionId: () => "session",
    renew: async (_, refresh) => refresh === "refresh-1" ? { token:"access-2", refreshToken:"refresh-2" } : (++serial, null),
    valid:async () => true,
    load:async () => ({version:1}),
  };
  const login = await call(store, {action:"login", role:"worker", remember:true, args:{username:user.name,password:"test-password"}});
  assert.equal(login.refreshToken,"refresh-1");
  assert.equal(login.username,user.name);
  assert.ok(!JSON.stringify(user.sessions).includes("refresh-1"));
  assert.ok(!JSON.stringify(user.sessions).includes("test-password"));
  const denied = await call(store,{action:"renew", username:user.name,refreshToken:"invalid"});
  assert.ok(denied.error);
  const renewed=await call(store,{action:"renew",username:user.name,refreshToken:login.refreshToken});
  assert.equal(renewed.refreshToken,"refresh-2");
  assert.ok((await call(store,{action:"version",username:user.name,token:login.token})).error);
  assert.equal((await call(store,{action:"version",username:user.name,token:renewed.token})).version,1);
  await call(store,{action:"logout",username:user.name,refreshToken:renewed.refreshToken});
  assert.ok((await call(store,{action:"renew",username:user.name,refreshToken:renewed.refreshToken})).error);
  const second = await call(store, {action:"login", role:"worker", remember:true, args:{username:user.name,password:"test-password"}});
  user.disabled=true;
  assert.ok((await call(store,{action:"renew",username:user.name,refreshToken:second.refreshToken})).error);
  assert.equal(serial,0);
});
