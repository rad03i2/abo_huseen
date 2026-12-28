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
   // Like postgres.js, encode values bound directly as jsonb. Already serialized
   // JSON should be bound as text and cast on the database side.
   return (await db.query(query,params.map((p,i)=>parts[i+1].startsWith("::jsonb")
     ? JSON.stringify(p) : Array.isArray(p)?"{"+p.join(",")+"}":p))).rows;
 };
 try{
   await db.exec("create role anon;create role authenticated;create schema auth;create table auth.users(id uuid primary key);create function auth.uid() returns uuid language sql as $$select null::uuid$$;create function auth.jwt() returns jsonb language sql as $$select '{}'::jsonb$$;");
   for(const file of ["20261201000000_sijil.sql","20261201000001_changes.sql","20261220000003_communication.sql","20261228000001_chat_access.sql"])await db.exec(await readFile("supabase/migrations/"+file,"utf8"));
   const org=id(),p=id(),w1=id(),w2=id(),m=id(),u1=id(),u2=id(),other=id(),otherOrg=id();
   await sql`insert into sijil.organizations values(${org},'test'),(${otherOrg},'other')`;
   await sql`insert into sijil.projects values(${org},${p},${JSON.stringify({name:"مجمع",owner:"أبو حسين",currency:"د.ع"})}::text::jsonb)`;
   for(const [w,name,code] of [[w1,"ماهر","W1001"],[w2,"طه","W1002"]]){
    await sql`insert into sijil.workers values(${org},${w},${JSON.stringify({name,code})}::text::jsonb)`;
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
   await sql`insert into sijil.memberships(uid,org,username,security_state) values(${lead},${org},'lead',${JSON.stringify({supervisor:true,sites:[id()],sessions:[]})}::text::jsonb)`;
   await assert.rejects(communicate(sql,leadUser,{project:p,action:"comm"}),/لا صلاحية/);
   await sql`update sijil.memberships set security_state=${JSON.stringify({display:"مشرف",supervisor:true,sites:[p],photo:"fixture",sessions:[]})}::text::jsonb where uid=${lead}`;
   const msg=await communicate(sql,leadUser,{project:p,action:"chatSend",args:{key:id(),message:"رسالة اختبار"}});
   assert.equal(msg.messages[0].name,"مشرف");
   assert.equal(msg.messages[0].supervisor,true);
   assert.equal(msg.photos[msg.messages[0].portraitKey],"fixture");
   const op=(user,action,args={})=>communicate(sql,user,{project:p,action,args});
   const team=await op(leadUser,"staffSend",{key:id(),message:"خاص بالإدارة"});
   const seq=team.messages[0].seq;
   assert.equal(team.memberCount,2);
   assert.equal((await op(manager,"staffComm")).messages[0].message,"خاص بالإدارة");
   assert.equal((await op(maher,"comm")).messages.some(x=>x.seq===seq),false);
   assert.equal((await op(maher,"comm")).members,undefined);
   assert.equal((await op(manager,"comm")).members.length,4);
   await assert.rejects(op(maher,"staffComm"));
   await assert.rejects(op(maher,"chatReact",{seq,reaction:"👍"}));
   await assert.rejects(op(maher,"chatSend",{message:"reply",reply:seq,key:id()}));
   const msgId=msg.messages[0].seq;
   const reacted=await op(taha,"chatReact",{seq:msgId,reaction:"❤️"});
   assert.equal(reacted.messages[0].reactions[0].mine,true);
   const photo="/9j/4AAQSkZJRgABAQEAAAAAAAD/2Q==";
   const reply=await op(maher,"chatSend",{key:id(),message:"@طه",mentions:["طه"],reply:msgId,mediaType:"photo",media:photo});
   assert.equal(reply.messages[0].quote.message,"رسالة اختبار");
   assert.equal(reply.messages[0].media,undefined);
   assert.deepEqual(reply.messages[0].mentions,["طه"]);
   assert.equal((await op(taha,"chatMedia",{seq:reply.messages[0].seq})).media,photo);
   await assert.rejects(op(manager,"staffMedia",{seq:reply.messages[0].seq}));
   await assert.rejects(op(taha,"chatSend",{key:id(),message:"فحص",mediaType:"voice",media:photo}));
   assert.equal((await op(taha,"chatNames",{prefix:"ما"})).names[0],"ماهر");
   assert.equal((await op(manager,"staffComm")).chatUnread,1);
   assert.equal((await op(manager,"staffRead",{through:seq})).chatUnread,0);
   const device="a".repeat(64);
   await op(maher,"pinRequest",{device});
   const reset=(await op(manager,"pinList")).requests[0];
   await assert.rejects(op(leadUser,"pinSet",{id:reset.id,pin:"1234"}));
   await op(manager,"pinSet",{id:reset.id,pin:"1256"});
   assert.equal((await op(maher,"pinVerify",{device,pin:"0000"})).ok,false);
   assert.equal((await op(maher,"pinVerify",{device,pin:"1256"})).ok,true);
   assert.equal((await op(maher,"pinVerify",{device,pin:"1256"})).ok,false);
   const join=async(user,action='chatCall')=>op(user,action,{mode:'join'});
   await assert.rejects(join(maher,'staffCall'));
   const host=await join(manager),guest=await join(maher),third=await join(taha);
   assert.equal(third.peers.length,2);
   assert.ok(third.peers.every(x=>!x.name&&!x.account));
   const sync=(user,endpoint,packets=[],through=0)=>op(user,'chatCall',{mode:'sync',endpoint,packets,through});
   await assert.rejects(sync(taha,guest.endpoint));
   const packet={type:'offer',value:'test',key:id(),to:guest.endpoint};
   assert.equal((await sync(manager,host.endpoint,[packet])).peers.length,2);
   await sync(manager,host.endpoint,[packet]);
   assert.equal((await sync(taha,third.endpoint)).incoming.length,0);
   const received=await sync(maher,guest.endpoint);
   assert.equal(received.incoming.length,1);
   assert.deepEqual(received.incoming[0].packet,{type:"offer",value:"test"});
   assert.equal((await sync(maher,guest.endpoint,[],received.incoming[0].seq)).incoming.length,0);
   await op(maher,'chatCall',{mode:'leave',endpoint:guest.endpoint});
   assert.equal((await sync(manager,host.endpoint)).peers.length,1);
   await assert.rejects(sync(maher,guest.endpoint));
   await db.exec("set role authenticated");await assert.rejects(db.query("select * from sijil.inbox"),/permission denied/);
 }finally{await db.close();}
});
