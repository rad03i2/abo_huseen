import {test} from "node:test";
import assert from "node:assert/strict";
import {randomUUID as id} from "node:crypto";
import {blank} from "../supabase/functions/sijil/commands.mjs";
import {serve} from "../supabase/functions/sijil/service.mjs";
import {firstName,generated,freeName} from "../supabase/functions/sijil/accounts.mjs";
import {today} from "../supabase/functions/sijil/rules.mjs";

test("Arabic first name, alphabetic collision suffixes and ten characters",async()=>{
  assert.equal(firstName(" أَحْمَد محمود أحمد "),"ahmed");
  assert.equal(firstName("طه محمد"),"taha");
  assert.equal(firstName("مَاهِر علي"),"maher");
  assert.equal(firstName("رضوان"),"radwan");
  assert.equal(await freeName({taken:async n=>n.length<=6},"أحمد"),"ahmedaa");
  for(let n=0;n<100;n++)assert.match(generated(),/^(?=.*[A-Z])(?=.*[a-z])(?=.*\d)[A-Za-z0-9]{10}$/);
});

async function fixture(){
  const db=blank(), people=[],passwords=new Map(),vault=new Map(),ops=new Map(),org=id();
  const store={
    async create(name,worker,org,pwd){
      const u={uid:id(),name,worker,org,disabled:false,sessions:[],attempts:0};
      people.push(u);passwords.set(u.uid,pwd);return u;
    },
    async password(u,p){passwords.set(u.uid,p)},
    async protect(u,p){const ref=u.secretRef??id();vault.set(ref,p);return ref},
    async reveal(u){return vault.get(u.secretRef)},
    async taken(name){return people.some(x=>x.name===name)},
    async find(name){return people.find(x=>x.name===name)},
    async invitee(digest){return people.find(x=>[x.qrInvite,x.linkInvite].some(i=>i?.digest===digest))},
    async load(){return db},
    async save(){},
    async accounts(){return people},
    async valid(){return true},
    async verify(u,p){return passwords.get(u.uid)===p?{token:id(),refreshToken:id()}:null},
    async operation(org,uid,k){return ops.get(uid+k)},
    async commit(db,u,k,op){ops.set(u.uid+k,op)}
  };
  const login=(username,password,role="manager")=>serve(store,{action:"login",remember:true,role,args:{username,password}});
  const owner=await store.create("test.owner@example.invalid",null,org,id());
  const manager=await login(owner.name,passwords.get(owner.uid));
  const run=(account,project,action,args={},key=id(),version=db.version)=>serve(store,{token:account.token,username:account.username,action,args,project,date:today(),version,key});
  const project=async(name)=>(await run(manager,null,"createProject",{
    name,owner:"المدير",contractor:"طرف",label:"المقاول",standard:480,currency:"د.ع",book:today(),
    rates:Array.from({length:5},(_,i)=>({unit:i%2?"عمود":"متر",price:null}))
  })).project;
  return {db,people,login,run,manager,project,ops,store};
}

test("provision once, no cleartext in ordinary snapshots or retry results, disable revokes all sessions",async()=>{
  const {db,run,people,login,manager,project,ops,store}=await fixture();
  const a=await project("موقع أ");
  const input={name:"أحمد محمود",standard:480},key=id();
  const w=await run(manager,a,"createWorker",input,key);
  assert.equal((await run(manager,a,"createWorker",input,key,1)).worker,w.worker);
  assert.equal(people.length,2);
  const account=await run(manager,a,"shareLogin",{worker:w.worker});
  assert.equal(account.username,"ahmed");
  assert.deepEqual(await run(manager,a,"shareLogin",{worker:w.worker}),account);
  const worker=await login(account.username,account.password,"worker");
  assert.ok(worker.token);
  const second=await login(account.username,account.password,"worker");
  const fresh=await project("موقع ب");
  const empty=await run(manager,fresh,"read");
  assert.deepEqual(empty.workers,[]);assert.deepEqual(empty.others,[]);
  await assert.rejects(run(manager,fresh,"shareLogin",{worker:w.worker}));
  await assert.rejects(run(worker,fresh,"read"));
  const next=await run(manager,fresh,"createWorker",input);
  assert.equal((await run(manager,fresh,"shareLogin",{worker:next.worker})).username,"ahmeda");
  await assert.rejects(run(worker,a,"shareLogin",{worker:w.worker}));
  await assert.rejects(run(manager,fresh,"assign",{worker:w.worker}));
  await run(manager,a,"setAccess",{worker:w.worker,enabled:false});
  await assert.rejects(run(worker,a,"read"),/انتهت/);
  await assert.rejects(serve(store,{action:"renew",username:worker.username,refreshToken:second.refreshToken}),/انتهت/);
  assert.ok((await login(account.username,account.password,"worker")).error);
  await assert.rejects(run(manager,a,"shareLogin",{worker:w.worker}));
  await run(manager,a,"setAccess",{worker:w.worker,enabled:true});
  await assert.rejects(run(worker,a,"read"),/انتهت/);
  assert.ok((await login(account.username,account.password,"worker")).token);
  const snapshot=await run(manager,a,"read");
  assert.equal(snapshot.workers[0].shareable,true);
  assert.equal(JSON.stringify([snapshot,people,[...ops],db]).includes(account.password),false);
});

test("supervisor scope is enforced by service even for forged manager actions",async()=>{
  const {run,manager,login,project}=await fixture();
  const a=await project("موقع أ"),b=await project("موقع ب");
  const args={username:"lead",password:id(),display:"مشرف اختبار",sites:[a]};
  await assert.rejects(run(manager,a,"newSupervisor",{...args,sites:[id()]}));
  await run(manager,a,"newSupervisor",args);
  const u=await login(args.username,args.password);
  assert.ok(u.token);
  assert.equal((await run(manager,a,"shareLogin",{username:"lead"})).password,args.password);
  const read=await run(u,a,"read");
  assert.deepEqual(read.projects.map(x=>x.id),[a]);
  assert.equal(read.supervisors,undefined);
  assert.equal(read.display,args.display);
  await assert.rejects(run(u,b,"read"));
  await assert.rejects(run(u,b,"pdf"));
  for(const op of ["settings","archiveProject","createProject","shareLogin","newSupervisor","setAccess","issueWorker","disableAccess","assign"])
    await assert.rejects(run(u,a,op,args));
  const w=await run(u,a,"createWorker",{name:"حسن",standard:480});
  await assert.rejects(run(u,a,"shareLogin",{worker:w.worker}));
  await assert.rejects(run(u,a,"portrait",{photo:"invalid"}));
  await run(manager,a,"setAccess",{username:"lead",enabled:false});
  await assert.rejects(run(u,a,"read"),/انتهت/);
});

test("worker credentials meet the ten-character policy on creation and reissue",async()=>{
  const {run,login,manager,project,store}=await fixture();
  const site=await project("موقع تجريبي");
  const policy=/^(?=.*[A-Z])(?=.*[a-z])(?=.*[0-9])[A-Za-z0-9]{10}$/;
  const create=store.create, update=store.password;
  store.create=async(name,worker,org,pwd)=>{
    assert.ok(policy.test(pwd),"Auth would reject the generated password");
    return create(name,worker,org,pwd);
  };
  store.password=async(user,pwd)=>{
    assert.ok(policy.test(pwd),"Auth would reject the replacement password");
    return update(user,pwd);
  };
  const {worker}=await run(manager,site,"createWorker",{name:"عامل",standard:480});
  const share=()=>run(manager,site,"shareLogin",{worker});
  const original=await share();
  const session=await login(original.username,original.password,"worker");
  assert.ok(session.token);
  await run(manager,site,"issueWorker",{worker});
  const replacement=await share();
  assert.equal(replacement.username,original.username);
  assert.ok(policy.test(replacement.password));
  assert.ok(original.password!==replacement.password);
  assert.ok((await login(original.username,original.password,"worker")).error);
  await assert.rejects(run(session,site,"read"),/انتهت/);
  assert.ok((await login(replacement.username,replacement.password,"worker")).token);
  assert.ok((await share()).password===replacement.password);
});

test("owner invitations are private, worker-only, single-use and revocable", async () => {
  const {store,run,manager,project,people,db,ops,login}=await fixture();
  const p=await project("اختبار"), other=await project("ثان");
  const {worker}=await run(manager,p,"createWorker",{name:"بسام",standard:480});
  const invite=(qr=true)=>run(manager,p,"workerInvite",{worker,qr});
  const redeem=(code,role="worker")=>serve(store,{action:"loginInvite",role,remember:true,args:{code}});
  const x=people.find(u=>u.worker===worker);
  await assert.rejects(run(manager,other,"workerInvite",{worker,qr:true}));
  const qr=await invite(), link=await invite(false);
  assert.equal(qr.password,undefined);
  assert.equal(link.password.length,10);
  assert.match(qr.code,/^[a-f0-9]{48}$/);
  assert.equal(JSON.stringify([people,db,[...ops],await run(manager,p,"read")]).includes(qr.code),false);
  assert.ok((await redeem(qr.code,"manager")).error);
  assert.ok((await redeem("b".repeat(48))).error);
  const session=await redeem(qr.code);
  assert.ok(session.token && session.refreshToken);
  assert.equal(session.username,link.username);
  assert.equal(session.password,undefined);
  assert.ok((await redeem(qr.code)).error);
  await assert.rejects(run(session,p,"workerInvite",{worker,qr:true}));
  assert.ok((await redeem(link.code)).token);
  const old=await invite(), fresh=await invite();
  assert.ok((await redeem(old.code)).error);
  x.qrInvite.until=Date.now()-1;
  assert.ok((await redeem(fresh.code)).error);
  const paused=await invite();
  await run(manager,p,"setAccess",{worker,enabled:false});
  assert.ok((await redeem(paused.code)).error);
  await run(manager,p,"setAccess",{worker,enabled:true});
  assert.ok((await redeem(paused.code)).error);
  const reset=await invite(false);
  await run(manager,p,"issueWorker",{worker});
  assert.ok((await redeem(reset.code)).error);
  const issued=await invite(false);
  assert.ok((await login(issued.username,issued.password,"worker")).token);
});

test('restricted supervisors manage workers, never delegate; full access remains site bound',async()=>{
 const {run,login,manager,project,store}=await fixture();
 const a=await project('أ'),b=await project('ب');
 const user={display:'سالم',username:'salem',password:id(),sites:[a],grant:'team'};
 await run(manager,a,'newSupervisor',user);
 const lead=await login(user.username,user.password);
 const other={...user,username:'another'};
 await assert.rejects(run(lead,a,'newSupervisor',other));
 await run(manager,a,'setGrant',{username:user.username,grant:'full'});
 const auth=await login(user.username,user.password);
 await assert.rejects(run(auth,a,'newSupervisor',{...other,sites:[b]}));
 await run(auth,a,'newSupervisor',other);
 const link=await run(manager,a,'supervisorInvite',{username:other.username});
 const redeem=role=>serve(store,{action:'loginInvite',role,args:{code:link.code}});
 assert.ok((await redeem('worker')).error);
 assert.ok((await redeem('manager')).token);
 assert.ok((await redeem('manager')).error);
 await assert.rejects(run(auth,a,'setGrant',{username:user.username,grant:'team'}));
});

test('limited grants enforce categories on writes and previews',async()=>{
 const {run,login,manager,project}=await fixture(),p=await project('موقع');
 const a={username:"limited",password:id(),display:"مشرف",sites:[p],grant:"limited",permissions:["workers"]};
 await run(manager,p,'newSupervisor',a);
 const session=await login(a.username,a.password);
 const w=await run(session,p,'createWorker',{name:'تجريبي',standard:480});
 assert.ok(w.worker);
 await assert.rejects(run(session,p,'shareLogin',{worker:w.worker}),/صلاحية/);
 await assert.rejects(run(session,p,'postWorkerPayment',{}),/صلاحية/);
 await assert.rejects(run(session,p,'setGrant',{username:a.username,grant:"full"}),/صلاحية/);
});
