import { PGlite } from "@electric-sql/pglite";
import { readFile } from "node:fs/promises";
import { randomUUID as id } from "node:crypto";
import test from "node:test";
import assert from "node:assert/strict";
import { communicate,publishNotices } from "../supabase/functions/sijil/communication.mjs";

test("private project chat, idempotent sending, unread counts and personal payment notices",async()=>{
 const db=new PGlite();
 const sql=async(parts,...params)=>{
   const query=parts.map((p,i)=>i? "$"+i+p:p).join("");
   return (await db.query(query,params.map(p=>Array.isArray(p)?"{"+p.join(",")+"}":p))).rows;
 };
 try{
   await db.exec("create role anon;create role authenticated;create schema auth;create table auth.users(id uuid primary key);create function auth.uid() returns uuid language sql as $$select null::uuid$$;create function auth.jwt() returns jsonb language sql as $$select '{}'::jsonb$$;");
   for(const file of ["20261201000000_sijil.sql","20261201000001_changes.sql","20261220000003_communication.sql"])await db.exec(await readFile("supabase/migrations/"+file,"utf8"));
   const org=id(),p=id(),w1=id(),w2=id(),m=id(),u1=id(),u2=id(),other=id(),otherOrg=id();
   await sql`insert into sijil.organizations values(${org},'test'),(${otherOrg},'other')`;
   await sql`insert into sijil.projects values(${org},${p},${JSON.stringify({name:"مجمع",owner:"أبو حسين",currency:"د.ع"})}::jsonb)`;
   for(const [w,name,code] of [[w1,"ماهر","W1001"],[w2,"طه","W1002"]]){
    await sql`insert into sijil.workers values(${org},${w},${JSON.stringify({name,code})}::jsonb)`;
    await sql`insert into sijil.assignments values(${org},${p},${w})`;
   }
   for(const [uid,o,worker,name] of [[m,org,null,"manager"],[u1,org,w1,"maher"],[u2,org,w2,"taha"],[other,otherOrg,null,"foreign"]]){
    await sql`insert into auth.users values(${uid})`;
    await sql`insert into sijil.memberships(uid,org,username,worker) values(${uid},${o},${name},${worker})`;
   }
   const manager={uid:m,org,name:"manager"},maher={uid:u1,org,worker:w1,name:"maher"},taha={uid:u2,org,worker:w2,name:"taha"};
   await assert.rejects(communicate(sql,{uid:other,org:otherOrg,name:"foreign"},{project:p,action:"comm"}),/لا صلاحية/);
   const send={project:p,action:"chatSend",args:{message:"السلام عليكم",key:id()}};
   let r=await communicate(sql,maher,send); assert.equal(r.messages.length,1);assert.equal(r.messages[0].mine,true);
   await communicate(sql,maher,send);
   r=await communicate(sql,manager,{project:p,action:"comm"});
   assert.equal(r.messages.length,1);assert.equal(r.chatUnread,1);assert.equal(r.unread,1);assert.equal(r.messages[0].name,"ماهر");
   const separated=await communicate(sql,manager,{project:p,action:"comm",args:{splitInbox:true}});
   assert.equal(separated.unread,0);assert.equal(separated.chatUnread,1);assert.equal(separated.notices.length,0);
   assert.equal(separated.deviceNotices[0].kind,"chat");
   await communicate(sql,manager,{project:p,action:"commRead",args:{splitInbox:true,through:r.notices[0].seq}});
   assert.equal((await communicate(sql,manager,{project:p,action:"comm"})).unread,1);
   r=await communicate(sql,manager,{project:p,action:"chatRead",args:{through:r.messages[0].seq}});
   assert.equal(r.chatUnread,0);assert.equal(r.unread,0);
   await publishNotices(sql,{projects:[{id:p,name:"مجمع",owner:"أبو حسين",currency:"د.ع"}]},manager,{
     audit:[{project:p,version:1,date:"2026-12-20",worker:w1}],entries:[{project:p,version:1,worker:w1,kind:"payment",type:"سلفة",amount:-45000,date:"2026-12-20"}],requests:[]});
   r=await communicate(sql,maher,{project:p,action:"comm"});assert.equal(r.notices[0].title,"سلفة جديدة");assert.match(r.notices[0].body,/٤٥|45/);
   const isolated=await communicate(sql,taha,{project:p,action:"comm"});
   assert.equal(isolated.notices.some(n=>n.title==="سلفة جديدة"),false);
   const lead=id(), leadUser={uid:lead,org,name:"lead"};
   await sql`insert into auth.users values(${lead})`;
   await sql`insert into sijil.memberships(uid,org,username,security_state) values(${lead},${org},'lead',${JSON.stringify({supervisor:true,sites:[id()],sessions:[]})}::jsonb)`;
   await assert.rejects(communicate(sql,leadUser,{project:p,action:"comm"}),/لا صلاحية/);
   await sql`update sijil.memberships set security_state=${JSON.stringify({display:"مشرف",supervisor:true,sites:[p],photo:"fixture",sessions:[]})}::jsonb where uid=${lead}`;
   const msg=await communicate(sql,leadUser,{project:p,action:"chatSend",args:{key:id(),message:"رسالة اختبار"}});
   assert.equal(msg.messages[0].name,"مشرف");
   assert.equal(msg.messages[0].supervisor,true);
   assert.equal(msg.photos[msg.messages[0].portraitKey],"fixture");
   await db.exec("set role authenticated");await assert.rejects(db.query("select * from sijil.inbox"),/permission denied/);
 }finally{await db.close();}
});
