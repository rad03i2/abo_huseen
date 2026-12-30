import {groupTools} from "./group.mjs";
import { Buffer } from "node:buffer";
import { createHash, createHmac, randomBytes } from "node:crypto";
import { check } from "./rules.mjs";
const cap = (v) => Number.isSafeInteger(Number(v)) && Number(v)>0 ? Number(v) : 9007199254740991;
const fmt = (v) => new Intl.NumberFormat("ar-IQ").format(Math.abs(Number(v)||0));
const eligible = (sql,o,p) => sql`select m.uid, m.worker, m.security_state ? 'supervisor' as supervisor, m.security_state->>'photo' as photo, coalesce(w.body->>'name',m.security_state->>'display',p.body->>'owner','المدير') as name, w.body->>'code' as code
 from sijil.memberships m join sijil.projects p on p.org=m.org and p.id=${p}
 left join sijil.workers w on w.org=m.org and w.id=m.worker
 where m.org=${o} and not m.disabled and not(m.security_state ? 'activation')
 and (not (m.security_state ? 'supervisor') or (m.security_state->'sites') ? p.id::text)
 and (m.worker is null or (coalesce(w.body->>'archived','false')<>'true' and exists(select 1 from sijil.assignments a where a.org=m.org and a.project=p.id and a.worker=m.worker)))`;
async function invalidate(sql,uids){
 if(uids.length) await sql`insert into public.sijil_changes(recipient) select unnest(${uids}::uuid[]) on conflict(recipient) do update set nonce=gen_random_uuid()`;
}
const positive = n => Number.isSafeInteger(n) && n>0;
const hash = x=>createHash("sha256").update(x).digest("hex");
const pinHash = (id,pin,secret)=>createHmac("sha256",secret).update("sijil-pin-v1:"+id+":"+pin).digest("hex");
const testSecret=randomBytes(32).toString("hex");
async function pinFlow(sql,u,q,me,members,secret){
 const {project:p,action, args:a}=q;
 const owner = !me.worker && !me.supervisor;
 if(action==="pinRequest"||action==="pinVerify"){
   check(!owner && typeof a.device==="string" && /^[0-9a-f]{64}$/.test(a.device),"طلب غير صالح");
   const device=hash(a.device);
   if(action==="pinRequest"){
     const [request]=await sql`insert into sijil.pin_requests(org,project,requester,device)
       values(${u.org},${p},${u.uid},${device})
       on conflict(requester,device) do update set id=gen_random_uuid(),created=now(),project=excluded.project,verifier=null,expires=null,attempts=0
       where sijil.pin_requests.created<now()-interval '5 minutes' returning id`;
     if(request){
       const hosts=members.filter(m=>!m.worker&&!m.supervisor);
       for(const h of hosts)await sql`insert into sijil.inbox(org,project,recipient,kind,title,body) values(${u.org},${p},${h.uid},'pin','طلب رمز قفل جديد',${me.name+" • راجع طلبات القفل في المزيد"})`;
       await invalidate(sql,hosts.map(m=>m.uid));
     }
     return {ok:true};
   }
   check(typeof a.pin==="string" && /^[0-9]{4}$/.test(a.pin));
   const [row]=await sql`select id,verifier from sijil.pin_requests where org=${u.org} and project=${p} and requester=${u.uid} and device=${device} and attempts<5 and expires>now() for update`;
   if(!row)return {ok:false};
   if(pinHash(row.id,a.pin,secret)!==row.verifier){
     await sql`update sijil.pin_requests set attempts=attempts+1 where id=${row.id}`;
     return {ok:false};
   }
   await sql`delete from sijil.pin_requests where id=${row.id}`;
   return {ok:true};
 }
 check(owner,"للمدير الأساسي فقط");
 const pending=await sql`select id,requester,created::text from sijil.pin_requests where org=${u.org} and project=${p} and created>now()-interval '1 day' and verifier is null order by created desc`;
 const requests=pending.flatMap(r=>{
   const m=members.find(x=>x.uid===r.requester && (x.worker||x.supervisor));
   return m?[{id:r.id,name:m.name,code:m.code,created:r.created}]:[];
 });
 if(action==="pinList")return {requests};
 check(requests.some(r=>r.id===a.id)&&typeof a.pin==="string"&&/^[0-9]{4}$/.test(a.pin),"تحقق من الطلب والرمز");
 const [done]=await sql`update sijil.pin_requests set verifier=${pinHash(a.id,a.pin,secret)},expires=now()+interval '15 minutes' where id=${a.id} and org=${u.org} and project=${p} and verifier is null returning requester`;
 check(done,"لم يعد الطلب متاحاً");
 await sql`insert into sijil.inbox(org,project,recipient,kind,title,body) values(${u.org},${p},${done.requester},'pin','رمز قفل جديد','راجع المدير لاستلام الرمز المؤقت خلال 15 دقيقة')`;
 await invalidate(sql,[done.requester]);
 return {ok:true};
}
// Endpoints are random per join. No account identifiers appear in signaling.
// Resolve identities on the server, including project assignment on every operation.
// Thread IDs alone grant no access. Supervisors have separate conversations.
async function privateContact(sql,u,p,me,members,action,a,relay){
 const byId=new Map(members.map(m=>[m.uid,m]));
 if(action==="directOpen"){
   const target=members.find(m=>m.worker && m.worker===a.worker);
   check(!me.worker&&target,"لا يوجد حساب عامل مفعّل في هذا المشروع");
   const [row]=await sql`insert into sijil.direct_threads(org,project,admin_id,member_id)
     values(${u.org},${p},${u.uid},${target.uid}) on conflict(org,project,admin_id,member_id)
     do update set admin_id=excluded.admin_id returning id`;
   return {direct:row.id,name:target.name};
 }
 if(action==="directList"){
   const threads=await sql`select t.id as direct,t.admin_id,t.member_id,last.message,last.created::text as created,
       (select count(*)::int from sijil.inbox i where i.direct_id=t.id and i.recipient=${u.uid} and i.kind='chat' and i.read_at is null) as unread
     from sijil.direct_threads t cross join lateral (select message,created,seq from sijil.direct_messages
       where thread=t.id order by seq desc limit 1) last
     where t.org=${u.org} and t.project=${p} and (t.admin_id=${u.uid} or t.member_id=${u.uid}) order by last.seq desc`;
   return {threads:threads.flatMap(t=>{
     const admin=byId.get(t.admin_id),worker=byId.get(t.member_id);
     if(!admin||admin.worker||!worker?.worker)return [];
     const other=me.worker?admin:worker;
     return [{direct:t.direct,name:other.name,role:other.worker?"عامل":other.supervisor?"مشرف":"مدير",
       message:t.message,created:t.created,unread:t.unread}];
   })};
 }
 check(typeof a.direct==="string"&&/^[a-f0-9-]{36}$/.test(a.direct),"المحادثة غير متاحة");
 const [t]=await sql`select admin_id,member_id from sijil.direct_threads where id=${a.direct} and org=${u.org} and project=${p}
   and (admin_id=${u.uid} or member_id=${u.uid})`;
 const admin=byId.get(t?.admin_id),worker=byId.get(t?.member_id);
 check(admin&&!admin.worker&&worker?.worker,"المحادثة غير متاحة");
 const other=me.worker?admin:worker;
 if(action==="directCall"){
   check(!me.worker || a.mode!=="start","بدء المكالمة للإدارة فقط");
   if(a.mode==="join")check(typeof a.meeting==="string"&&a.meeting,"انتهت الدعوة");
   return voiceRoom(sql,u,p,me,[admin,worker],a,false,relay,a.direct);
 }
 if(me.worker){
   const [invited]=await sql`select 1 from sijil.direct_messages where thread=${a.direct} limit 1`;
   check(invited,"لم تبدأ المحادثة بعد");
 }
 if(action==="directSend"){
   const message=typeof a.message==="string"?a.message.trim():"";
   check(message&&message.length<=2000&&typeof a.key==="string"&&a.key.length>=12&&a.key.length<=100,"تحقق من نص الرسالة");
   const [saved]=await sql`insert into sijil.direct_messages(thread,sender,client_key,message)
     values(${a.direct},${u.uid},${"msg:"+a.key},${message}) on conflict(sender,client_key) do nothing returning seq`;
   if(saved){
     await sql`insert into sijil.inbox(org,project,recipient,kind,title,body,direct_id,direct_seq)
       values(${u.org},${p},${other.uid},'chat',${me.name+" • رسالة خاصة"},${message},${a.direct},${saved.seq})`;
     await invalidate(sql,[u.uid,other.uid]);
   }else{
     const [retry]=await sql`select 1 from sijil.direct_messages where thread=${a.direct} and sender=${u.uid}
       and client_key=${"msg:"+a.key} and message=${message}`;
     check(retry,"مفتاح الرسالة مستخدم");
   }
 }
 if(positive(a.through)){
   await sql`update sijil.inbox set read_at=now() where direct_id=${a.direct} and recipient=${u.uid} and kind='chat'
      and read_at is null and direct_seq<=${a.through}`;
 }
 const messages=await sql`select seq::float8 as seq,sender=${u.uid} as mine,message,created::text,meeting
   from sijil.direct_messages where thread=${a.direct} and seq<${cap(a.before)} order by seq desc limit 50`;
 const [host]=await sql`select meeting from sijil.voice_members where direct_id=${a.direct} and host and updated>now()-interval '35 seconds'`;
 return {name:other.name,direct:a.direct,messages,meeting:host?.meeting};
}

async function voiceRoom(sql,u,p,me,members,a,staff,relay,direct=null){
 const {mode,endpoint,packets=[],through=0}=a;
 check(["start","join","sync","leave","inspect"].includes(mode)&&Array.isArray(packets)&&packets.length<=60,"طلب مكالمة غير صالح");
 const roomKey=direct??p+(staff?":leads":":site");
 await sql`select pg_advisory_xact_lock(hashtext(${roomKey}))`;
 const ids=members.map(m=>m.uid);
 const [project]=await sql`select body from sijil.projects where org=${u.org} and id=${p}`;
 const room=await sql`select *, updated>=now()-interval '35 seconds' as fresh from sijil.voice_members
    where org=${u.org} and project=${p} and staff=${staff} and direct_id is not distinct from ${direct}::uuid`;
 const owner=room.find(x=>x.host);
 const mine=room.find(x=>x.account===u.uid && x.endpoint===endpoint);
 const manager=!me.worker&&!me.supervisor;
 const timedOut=direct && owner && !room.some(x=>!x.host&&x.fresh) &&
   (room.length>1 || !(await sql`select 1 from sijil.inbox where meeting=${owner.meeting} and kind='call' and read_at is null and created>now()-interval '40 seconds'`).length);
 const closing=mine && (direct||mine.host||manager) && mode==="leave";
 if(room.length && (timedOut||closing||!owner?.fresh||!ids.includes(owner.account)||project.body.archived)){
   await sql`delete from sijil.voice_members where org=${u.org} and project=${p} and staff=${staff} and direct_id is not distinct from ${direct}::uuid`;
   if(owner){
     await sql`update sijil.inbox set read_at=now() where meeting=${owner.meeting} and kind='call' and read_at is null`;
     await sql`insert into sijil.inbox(org,project,staff,recipient,kind,title,body,meeting,direct_id)
       select org,project,staff,recipient,'callEnd','انتهت المكالمة','انتهت المكالمة',meeting,direct_id
       from sijil.inbox where meeting=${owner.meeting} and kind='call' and created>now()-interval '45 seconds'`;
   }
   await invalidate(sql,ids);
   await sql`update sijil.chat_messages set ended_at=now() where meeting=${owner?.meeting??null}`;
   if(!["start","join"].includes(mode)||a.meeting||project.body.archived)return {ended:true,left:true};
   room.length=0;
 }
 if(mode==="leave"){
   if(mine)await sql`delete from sijil.voice_members where endpoint=${endpoint}`;
   return {left:true};
 }
 check(!project.body.archived,"المشروع مؤرشف");
 const current=room.length?owner:null;
 if(a.meeting && current?.meeting!==a.meeting)return {ended:true};
 await sql`delete from sijil.voice_members where org=${u.org} and project=${p} and staff=${staff} and direct_id is not distinct from ${direct}::uuid and (updated<now()-interval '35 seconds' or not (account=any(${ids}::uuid[])))`;
 if(mode==="inspect"){
   if(!a.meeting||!current)return {ended:true};
   const [inv]=await sql`select 1 from sijil.inbox where recipient=${u.uid} and meeting=${current.meeting} and kind='call' and read_at is null and created>now()-interval '40 seconds'`;
   return {live:true,ring:!!inv,full:room.filter(x=>x.fresh).length>=(direct?2:8)};
 }
 let self;
 const attempt=typeof a.key==="string"&&a.key.length>=12&&a.key.length<=100?a.key:null;
 if(mode==="start"||mode==="join"){
   if(mode==="start")check(attempt&&!a.meeting,"تعذر تحديد محاولة الاتصال");
   if(a.intent==="accept")check(mode==="join"&&a.meeting&&current,"انتهت الدعوة");
   const prior=room.find(r=>r.account===u.uid&&r.fresh);
   if(prior&&attempt&&prior.attempt===attempt)self=prior;
   else {
   if(mode==="start"){
     const [old]=direct?await sql`select 1 from sijil.direct_messages where sender=${u.uid} and client_key=${"meeting:"+attempt}`:await sql`select 1 from sijil.chat_messages where sender=${u.uid} and client_key=${"meeting:"+attempt}`;
     if(old)return {ended:true};
     check(!current,"توجد مكالمة جارية. انضم إليها من المجموعة");
   }
   if(a.incoming===true){
     const [valid]=await sql`select 1 from sijil.inbox where recipient=${u.uid} and meeting=${a.meeting??null} and kind='call' and read_at is null and created>now()-interval '40 seconds'`;
     check(valid,"انتهت الدعوة");
   }
   if(direct)check(current||mode==="start"&&!me.worker,"انتهت الدعوة");
   if(!current && me.worker){
     const [grant]=await sql`select 1 from sijil.call_grants where org=${u.org} and project=${p} and account=${me.uid}`;
     check(grant,"تحتاج إلى صلاحية لبدء مكالمة. يمكنك الانضمام إلى مكالمة قائمة");
   }
   check(!room.some(r=>r.account===u.uid&&r.fresh),"أنت متصل من جهاز آخر");
   check(room.filter(r=>r.fresh&&ids.includes(r.account)).length<8,"اكتمل عدد المشاركين في المكالمة");
   // Preserve one active seat per project/account across public and private rooms.
   await sql`delete from sijil.voice_members where org=${u.org} and project=${p} and staff=${staff} and account=${u.uid} and updated<now()-interval '35 seconds'`;
   const [busy]=await sql`select 1 from sijil.voice_members where org=${u.org} and project=${p} and staff=${staff} and account=any(${direct?ids:[u.uid]}::uuid[]) and direct_id is distinct from ${direct}::uuid and updated>now()-interval '35 seconds'`;
   check(!busy,"هناك مكالمة أخرى جارية");
   [self]=await sql`insert into sijil.voice_members(org,project,staff,account,meeting,host,attempt,direct_id)
     values(${u.org},${p},${staff},${me.uid},coalesce(${current?.meeting??null}::uuid,gen_random_uuid()),${!current},${attempt},${direct}) returning *`;
   if(current){
     const [restriction]=await sql`select 1 from sijil.room_state where org=${u.org} and project=${p} and staff=${staff} and account=${u.uid} and muted_meeting=${self.meeting}`;
     if(restriction){
       [self]=await sql`update sijil.voice_members set muted=true,silenced=true where endpoint=${self.endpoint} returning *`;
     }
   }
   if(!current){
     const title=me.name+(direct?" • مكالمة خاصة":" بدأ مكالمة");
     if(direct)await sql`insert into sijil.direct_messages(thread,sender,client_key,message,meeting)
       values(${direct},${u.uid},${"meeting:"+attempt},${title},${self.meeting})`;
     else await sql`insert into sijil.chat_messages(org,project,sender,client_key,name,code,worker,message,staff,meeting)
       values(${u.org},${p},${u.uid},${"meeting:"+(attempt??self.meeting)},${me.name},${me.code},${me.worker},${title},${staff},${self.meeting})`;
     for(const m of members.filter(m=>m.uid!==u.uid))await sql`insert into sijil.inbox(org,project,recipient,kind,title,body,staff,meeting,direct_id)
       values(${u.org},${p},${m.uid},'call',${title},${direct?"اتصال فردي":staff?"مجموعة المشرفين":"مجموعة المشروع"},${staff},${self.meeting},${direct})`;
     await invalidate(sql,ids);
   }else await sql`update sijil.inbox set read_at=now() where meeting=${self.meeting} and recipient=${u.uid} and kind='call'`;
   }
 }else{
   check(mine?.fresh&&current,"انتهت المكالمة");
   if(typeof a.hand==="boolean"&&!!mine.raised!==a.hand)await sql`update sijil.voice_members set raised=case when ${a.hand} then now() end where endpoint=${endpoint}`;
   if(["👏","👍","❤️","✅"].includes(a.gesture))await sql`update sijil.voice_members set gesture=${a.gesture},gesture_until=now()+interval '4 seconds' where endpoint=${endpoint}`;
   if(a.silence){
     check(!direct,"الكتم للمجموعة فقط");
     const target=room.find(r=>r.endpoint===a.silence.endpoint);
     check(manager && target && target.account!==u.uid && typeof a.silence.enabled==="boolean","لا صلاحية لكتم المشارك");
     await sql`insert into sijil.room_state(org,project,staff,account,muted_meeting)
       values(${u.org},${p},${staff},${target.account},${a.silence.enabled?current.meeting:null})
       on conflict(org,project,staff,account) do update set muted_meeting=excluded.muted_meeting`;
     await sql`update sijil.voice_members set silenced=${a.silence.enabled},muted=true where endpoint=${target.endpoint}`;
   }
   [self]=await sql`update sijil.voice_members set updated=now(),muted=silenced or ${a.muted===true},video=${a.video===true} where endpoint=${endpoint} and account=${me.uid} returning *`;
 }
 const peers=await sql`select endpoint,account,host,muted,silenced,video,raised,gesture,gesture_until from sijil.voice_members where meeting=${self.meeting} and account<>${me.uid}`;
 for(const packet of packets){
   if(!peers.some(x=>x.endpoint===packet.to))continue;
   check(["offer","answer","ice"].includes(packet.type)&&typeof packet.value==="string"&&packet.value.length<=64000&&typeof packet.key==="string"&&packet.key.length<=80);
   const payload=JSON.stringify({type:packet.type,value:packet.value});
   await sql`insert into sijil.voice_signals(source,destination,packet,nonce) values(${self.endpoint},${packet.to},${payload}::text::jsonb,${packet.key}) on conflict(source,nonce) do nothing`;
 }
 check(Number.isSafeInteger(through)&&through>=0);
 await sql`delete from sijil.voice_signals where destination=${self.endpoint} and (seq<=${through} or created<now()-interval '60 seconds')`;
 const incoming=await sql`select seq::float8 as seq,source,packet from sijil.voice_signals where destination=${self.endpoint} order by seq limit 80`;
 const hands=[self,...peers].filter(x=>x.raised).sort((x,y)=>new Date(x.raised)-new Date(y.raised));
 const card=r=>{
   const m=members.find(x=>x.uid===r.account);
   return {hand:hands.indexOf(r)+1,gesture:new Date(r.gesture_until)>new Date()?r.gesture:null,endpoint:r.endpoint,muted:r.muted,silenced:r.silenced,host:r.host,video:r.video,name:m.name,
     manager:!m.worker,code:m.code,...(m.photo&&!a.known?.includes?.(r.endpoint)?{photo:m.photo}:{})};
 };
 const response={endpoint:self.endpoint,meeting:self.meeting,manager:manager&&!direct,site:direct?members.find(x=>x.uid!==me.uid).name:project.body.name,
    self:card(self),incoming,peers:peers.map(card)};
 if(["start","join"].includes(mode)&&relay?.url&&relay?.key&&/^turns?:/.test(relay.url)){
   const username=(Math.ceil(Date.now()/1000)+7200)+":"+self.endpoint;
   response.relay={url:relay.url,username,password:createHmac("sha1",relay.key).update(username).digest("base64")};
 }
 return response;
}

export async function communicate(sql,u,q,secret=testSecret,relay={}){
 const p=q.project,a=q.args??{},staff=q.action.startsWith("staff");
 const op=staff?q.action.replace("staff","chat"):q.action;
 check(typeof p==="string" && /^[0-9a-f-]{36}$/i.test(p),"اختر المشروع أولاً");
 const split=a.splitInbox===true;
 const members=(await eligible(sql,u.org,p)).filter(m=>!staff||!m.worker);
 const me=members.find(x=>x.uid===u.uid);
 check(me,"لا صلاحية للمحادثة في هذا المشروع");
 if(op!=="chatCall"&&!q.action.startsWith("pin")){
   const [site]=await sql`select 1 from sijil.projects where org=${u.org} and id=${p} and coalesce(body->>'archived','false')<>'true'`;
   check(site,"المشروع مؤرشف");
 }
 if(q.action.startsWith("direct"))return privateContact(sql,u,p,me,members,op,a,relay);
 if(op==="chatCall")return voiceRoom(sql,u,p,me,members,a,staff,relay);
 if(q.action.startsWith("pin"))return pinFlow(sql,u,q,me,members,secret);
 const memberKey=m=>createHmac("sha256",secret).update("room:"+p+":"+staff+":"+m.uid).digest("hex").slice(0,32);
 if(op==="chatTools")return groupTools(sql,u,p,staff,me,members,memberKey,a,invalidate);
 if(op==="chatMute"){
   check(!me.worker&&!me.supervisor&&typeof a.enabled==="boolean","للمدير فقط");
   const target=members.find(m=>m.uid!==u.uid&&memberKey(m)===a.member);
   check(target,"عضو غير موجود");
   const minutes=a.minutes??0;
   check([0,60,1440,10080].includes(minutes));
   await sql`insert into sijil.room_state(org,project,staff,account,quiet,quiet_until) values(${u.org},${p},${staff},${target.uid},${a.enabled},
      case when ${a.enabled&&minutes>0} then now()+${minutes}*interval '1 minute' end)
     on conflict(org,project,staff,account) do update set quiet=excluded.quiet,quiet_until=excluded.quiet_until,typing_until=null`;
   await invalidate(sql,[u.uid,target.uid]);
   return {ok:true};
 }
 if(["chatTyping","chatSend","chatReact"].includes(op)){
   const [blocked]=await sql`select 1 from sijil.room_state where project=${p} and org=${u.org} and staff=${staff} and account=${u.uid} and quiet and (quiet_until is null or quiet_until>now())`;
   check(!blocked,"المجموعة للقراءة فقط");
   if(op==="chatTyping"){
     await sql`insert into sijil.room_state(org,project,staff,account,typing_until,recording)
       values(${u.org},${p},${staff},${u.uid},case when ${a.active===true} then now()+interval '6 seconds' end,${a.recording===true})
       on conflict(org,project,staff,account) do update set typing_until=excluded.typing_until,recording=excluded.recording where not sijil.room_state.quiet or sijil.room_state.quiet_until<=now()`;
     return {ok:true};
   }
   if(op==="chatSend")await sql`update sijil.room_state set typing_until=null where project=${p} and org=${u.org} and staff=${staff} and account=${u.uid}`;
 }
 if(op==="chatGrant"){
   check(!staff && !me.worker && typeof a.enabled==="boolean","لا صلاحية لتغيير إذن الاتصال");
   const target=members.find(m=>m.worker && memberKey(m)===a.member);
   check(target,"اختر عاملاً في هذا المشروع");
   await sql`select pg_advisory_xact_lock(hashtext(${p+":site"}))`;
   if(a.enabled)await sql`insert into sijil.call_grants(org,project,account,granted_by) values(${u.org},${p},${target.uid},${me.uid}) on conflict(org,project,account) do nothing`;
   else await sql`delete from sijil.call_grants where org=${u.org} and project=${p} and account=${target.uid}`;
   await invalidate(sql,members.filter(m=>!m.worker||m.uid===target.uid).map(m=>m.uid));
   return {ok:true};
 }
 if(op==="chatNames"){
   const prefix=typeof a.prefix==="string"?a.prefix.trim():"";
   if((!prefix&&!a.scoped)||prefix.length>40)return {names:[]};
   const choices=members.filter(x=>x.uid!==me.uid&&x.name.toLowerCase().startsWith(prefix.toLowerCase())).slice(0,6);
   return {names:[...new Set(choices.map(x=>x.name))],choices:a.scoped?choices.map(x=>({name:x.name,key:memberKey(x),
     ...(members.filter(m=>m.name===x.name).length>1?{disambiguate:x.worker?"عامل":x.supervisor?"مشرف":"مدير",photo:x.photo}:{})})):undefined};
 }
 if(op==="chatMedia"){
   check(positive(a.seq));
   const [row]=await sql`select media,media_type as type from sijil.chat_messages where org=${u.org} and project=${p} and staff=${staff} and seq=${a.seq} and not removed and media_type is not null`;
   check(row,"المرفق غير متاح");
   return row;
 }
 if(op==="chatSend"||op==="chatReact"){
   const [project]=await sql`select body from sijil.projects where org=${u.org} and id=${p}`;
   check(!project.body.archived,"المشروع مؤرشف");
 }
 if(op==="chatReact"){
   check(positive(a.seq)&&["👍","❤️","😂","👏","😮","😢","✅","👀","🛠️","🙏","⚠️",""].includes(a.reaction));
   const [msg]=await sql`select seq from sijil.chat_messages where org=${u.org} and project=${p} and staff=${staff} and seq=${a.seq} and not removed`;
   check(msg,"الرسالة غير متاحة");
   if(a.reaction)await sql`insert into sijil.chat_reactions(message,actor,reaction) values(${a.seq},${me.uid},${a.reaction}) on conflict(message,actor) do update set reaction=excluded.reaction`;
   else await sql`delete from sijil.chat_reactions where message=${a.seq} and actor=${me.uid}`;
   await invalidate(sql,members.map(x=>x.uid));
 }
 if(op==="chatSend"){
   const type=a.mediaType??null, media=a.media??null;
   if(type!==null||media!==null){
     check(["photo","voice"].includes(type)&&typeof media==="string"&& media.length<=880000 && media.length>=16 && media.length%4===0 && /^[A-Za-z0-9+/]+={0,2}$/.test(media),"حجم المرفق أو نوعه غير صالح");
     const header=Buffer.from(media.slice(0,24),"base64");
     check(type==="photo"?media.startsWith("/9j/"):header.subarray(4,8).toString()==="ftyp","المرفق غير صالح");
   }
   const message=(typeof a.message==="string"?a.message.trim():"")||(type==="photo"?"📷 صورة":type==="voice"?"🎙 رسالة صوتية":"");
   const key=typeof a.key==="string"?a.key:"", reply=a.reply??null;
   check(message.length>0&&message.length<=2000&&key.length>0&&key.length<=100,"اكتب رسالة لا تتجاوز 2000 حرف");
   if(reply!==null){
     check(positive(reply));
     const [parent]=await sql`select seq from sijil.chat_messages where org=${u.org} and project=${p} and staff=${staff} and seq=${reply} and not removed`;
     check(parent,"الرد غير متاح");
   }
   const names=a.mentions??[];
   check(Array.isArray(names)&&names.length<=12 && names.every(n=>typeof n==="string" && message.includes("@"+n)&&members.some(x=>x.name===n)),"راجع الأسماء المشار إليها");
   const targets=a.targets??null;
   if(targets!==null){
     check(Array.isArray(targets)&&targets.length<=12&&targets.length===names.length);
     for(const t of targets){
       const who=members.find(x=>x.uid!==me.uid&&memberKey(x)===t?.key);
       check(who&&names.includes(who.name)&&Number.isInteger(t.at)&&t.at>=0&&message.startsWith("@"+who.name,t.at)
           && !/[\p{L}\p{N}_]/u.test(message[t.at+who.name.length+1]??""),"تحقّق من الإشارة مجددًا");
     }
   }
   const everyone=a.everyone===true;
   if(everyone){
     check(!me.worker&&!me.supervisor && a.recipients===members.length-1 && /(?:^|\s)@الجميع(?:$|\s)/u.test(message),"راجع عدد الأعضاء وصلاحية الإشارة");
     await sql`select pg_advisory_xact_lock(hashtext(${p+":broadcast:"+staff}))`;
     const [recent]=await sql`select 1 from sijil.chat_messages where project=${p} and staff=${staff} and everyone and created>now()-interval '5 minutes' and client_key<>${key}`;
     check(!recent,"يمكن تنبيه الجميع مرة كل خمس دقائق");
   }
   const mapped=JSON.stringify(targets);
   const mentions=JSON.stringify([...new Set(names)]);
   const [row]=await sql`insert into sijil.chat_messages(org,project,sender,client_key,name,code,worker,message,staff,reply,mentions,media_type,media,mention_targets,everyone)
    values(${u.org},${p},${u.uid},${key},${me.name},${me.code},${me.worker},${message},${staff},${reply},array(select jsonb_array_elements_text(${mentions}::text::jsonb)),${type},${media},nullif(${mapped}::text,'null')::jsonb,${everyone})
    on conflict(sender,client_key) do nothing returning seq`;
   if(row){
     const recipients=members.filter(x=>x.uid!==u.uid);
     for(const m of recipients){
       const tagged=targets?targets.some(t=>t.key===memberKey(m)):names.includes(m.name)&&members.filter(x=>x.name===m.name).length===1;
       const title=me.name+(everyone||tagged?" • أشار إليك":staff?" • مجموعة المشرفين":" • رسالة جديدة");
       await sql`insert into sijil.inbox(org,project,recipient,kind,title,body,chat_seq,staff)
       values(${u.org},${p},${m.uid},'chat',${title},${message},${row.seq},${staff})`;
     }
     await invalidate(sql,members.map(x=>x.uid));
   }else{
     const [old]=await sql`select seq from sijil.chat_messages where sender=${u.uid} and client_key=${key} and project=${p} and staff=${staff} and message=${message} and reply is not distinct from ${reply} and media is not distinct from ${media} and everyone=${everyone} and mention_targets is not distinct from nullif(${mapped}::text,'null')::jsonb and to_jsonb(mentions)=${mentions}::text::jsonb`;
     check(old,"مفتاح الرسالة مستخدم");
   }
 }
 if(q.action==="commRead"){
   const through=cap(a.through??a.seq);
   check(through<9007199254740991,"حدد الإشعار");
   await sql`update sijil.inbox set read_at=now() where direct_id is null and org=${u.org} and project=${p} and recipient=${u.uid} and (not staff or ${!me.worker}) and (${split}=false or kind<>'chat') and seq<=${through} and (${a.seq!=null}=false or seq=${through}) and read_at is null`;
 }
 if(op==="chatRead"){
   const through=cap(a.through);
   check(through<9007199254740991,"حدد آخر رسالة");
   const [last]=await sql`select coalesce(max(seq),0) as seq from sijil.chat_messages where org=${u.org} and project=${p} and staff=${staff} and seq<=${through}`;
   if(staff)await sql`insert into sijil.staff_reads values(${u.org},${p},${u.uid},${last.seq}) on conflict(org,project,recipient) do update set last_seq=greatest(sijil.staff_reads.last_seq,excluded.last_seq)`;
   else await sql`insert into sijil.chat_reads values(${u.org},${p},${u.uid},${last.seq}) on conflict(org,project,recipient) do update set last_seq=greatest(sijil.chat_reads.last_seq,excluded.last_seq)`;
   await sql`update sijil.inbox set read_at=now() where direct_id is null and org=${u.org} and project=${p} and recipient=${u.uid} and chat_seq<=${last.seq} and chat_seq in (select seq from sijil.chat_messages where staff=${staff} and project=${p} and org=${u.org}) and read_at is null`;
 }
 const [count]=await sql`select count(*)::int as n from sijil.inbox where direct_id is null and kind<>'callEnd' and (not staff or ${!me.worker}) and org=${u.org} and project=${p} and recipient=${u.uid} and (${split}=false or kind<>'chat') and read_at is null`;
 const [chat]=await sql`select count(*)::int as n from sijil.chat_messages where org=${u.org} and project=${p} and staff=${staff} and sender<>${u.uid}
 and seq>coalesce(case when ${staff} then (select last_seq from sijil.staff_reads where org=${u.org} and project=${p} and recipient=${u.uid})
 else (select last_seq from sijil.chat_reads where org=${u.org} and project=${p} and recipient=${u.uid}) end,0)`;
 const messages=a.summary===true?[]:await sql`select m.seq::float8 as seq,m.meeting,m.revision,m.removed,m.activity is not null as interactive,m.confirm_read as ack,m.pinned_until>now() as pinned,m.name,m.code,m.worker as id,m.worker is null as manager,m.sender,m.sender=${u.uid} as mine,m.message,m.created::text,m.mentions,m.media_type as "mediaType",
 case when r.seq is not null then json_build_object('seq',r.seq,'name',r.name,'message',left(r.message,120)) end as quote,
 (select json_agg(t) from (select reaction as emoji,count(*)::int as n,bool_or(actor=${u.uid}) as mine,json_agg(actor) as actors from sijil.chat_reactions where message=m.seq group by reaction order by reaction)t) as reactions
 from sijil.chat_messages m left join sijil.chat_messages r on r.seq=m.reply and not r.removed and m.org=r.org and m.project=r.project and m.staff=r.staff
 where m.org=${u.org} and m.project=${p} and m.staff=${staff} and m.seq<${cap(a.beforeMessage)} order by m.seq desc limit 60`;
 const notices=await sql`select seq::float8 as seq,kind,title,body,created::text,read_at is not null as read
 from sijil.inbox where direct_id is null and kind<>'callEnd' and (not staff or ${!me.worker}) and org=${u.org} and project=${p} and recipient=${u.uid} and (${split}=false or kind<>'chat') and seq<${cap(a.beforeNotice)} order by seq desc limit 60`;
 const deviceNotices=split&&!a.beforeMessage&&!a.beforeNotice?await sql`select seq::float8 as seq,kind,staff,chat_seq::float8 as "chatSeq",title,body,created::text,read_at is not null as read
 from sijil.inbox where direct_id is null and kind<>'callEnd' and (not staff or ${!me.worker}) and org=${u.org} and project=${p} and recipient=${u.uid} order by seq desc limit 60`:undefined;
 if(split&& !me.worker)for(const notice of notices){
   if(notice.kind!=="request")continue;
   const match=members.filter(m=>m.worker&&notice.title==="طلب من "+m.name);
   if(match.length===1)notice.worker=match[0].worker;
 }
 const photos={}, byAccount=new Map(members.map(m=>[m.uid,m]));
 const describe=m=>{
   const key=memberKey(m);
   if(m.photo)photos[key]=m.photo;
   return {key,portraitKey:key,name:m.name,manager:!m.worker,supervisor:m.supervisor,
     ...(m.worker?{code:m.code}:{}),mine:m.uid===me.uid};
 };
 for(const msg of messages){
   const member=byAccount.get(msg.sender);
   if(member){
     if(member.supervisor)msg.supervisor=true;
     msg.portraitKey=describe(member).key;
   }
   for(const item of msg.reactions??[]){
     item.people=item.actors.map(id=>byAccount.get(id)).filter(Boolean).map(describe);
     delete item.actors;
   }
   delete msg.sender;
 }
 const pins=await sql`select seq::float8 as seq,name,message,revision,confirm_read as ack from sijil.chat_messages where org=${u.org} and project=${p} and staff=${staff} and pinned_until>now() and not removed order by seq desc limit 3`;
 const hidden=messages.length?await sql`select message::float8 as seq from sijil.group_marks where kind='hide' and actor=${u.uid} and message=any(${messages.map(m=>m.seq)}::bigint[])`:[];
 for(const msg of messages)if(hidden.some(h=>h.seq===msg.seq)){
    msg.message="مخفية لديك";msg.hidden=true;msg.quote=null;msg.mediaType=null;msg.reactions=[];
 }
 const grants=staff?[]:await sql`select account from sijil.call_grants where org=${u.org} and project=${p}`;
 const allowed=new Set(grants.map(r=>r.account));
 const canStart=!me.worker||allowed.has(u.uid);
 const [active]=await sql`select meeting,(select count(*)::int from sijil.voice_members b where b.meeting=h.meeting and b.updated>now()-interval '35 seconds') as participants from sijil.voice_members h where direct_id is null and org=${u.org} and project=${p} and staff=${staff} and updated>=now()-interval '35 seconds' and host and account=any(${members.map(m=>m.uid)}::uuid[]) limit 1`;
 const marks=a.summary===true?[]:staff?
   await sql`select recipient,last_seq::float8 as last from sijil.staff_reads where org=${u.org} and project=${p} and last_seq>0`:
   await sql`select recipient,last_seq::float8 as last from sijil.chat_reads where org=${u.org} and project=${p} and last_seq>0`;
 const readers=marks.flatMap(r=>byAccount.has(r.recipient)?[{...describe(byAccount.get(r.recipient)),lastSeq:r.last}]:[]);
 // Supervisors can administer worker call grants but cannot enumerate other administrators.
 const states=await sql`select account,quiet and (quiet_until is null or quiet_until>now()) as quiet,recording,typing_until>now() as typing from sijil.room_state where org=${u.org} and project=${p} and staff=${staff} and (quiet or typing_until>now())`;
 const quiet=new Set(states.filter(x=>x.quiet).map(x=>x.account));
 const recording=states.filter(x=>x.recording&&!x.quiet&&x.typing&&x.account!==u.uid&&byAccount.has(x.account)).map(x=>byAccount.get(x.account).name);
 const typing=states.filter(x=>!x.recording&&!x.quiet&&x.typing&&x.account!==u.uid&&byAccount.has(x.account)).map(x=>byAccount.get(x.account).name);
 const roster=me.worker||me.supervisor&&staff?undefined:members.filter(m=>!me.supervisor||m.worker)
   .map(m=>({...describe(m),quiet:quiet.has(m.uid),canStart:!m.worker||allowed.has(m.uid)}));
 const rings=split&&!staff&&!a.beforeMessage&&!a.beforeNotice?await sql`
   select i.seq::float8 as seq,i.direct_id as direct,i.kind,i.meeting,i.project,i.staff,i.title,i.body,ceil(extract(epoch from (i.created+interval '40 seconds'-now())))::int as remaining
   from sijil.inbox i join sijil.voice_members v on v.meeting=i.meeting and v.host and v.updated>now()-interval '35 seconds'
   where (i.direct_id is null or ${a.privateCapable===true}) and i.org=${u.org} and i.project=${p} and i.recipient=${u.uid} and i.kind='call' and i.read_at is null
   and i.created>now()-interval '40 seconds' and v.account<>${u.uid} and v.account=any(${members.map(m=>m.uid)}::uuid[])
   and (not i.staff or ${!me.worker}) order by i.seq desc limit 2`:undefined;
 const ended=rings?await sql`select distinct meeting from sijil.inbox where org=${u.org} and project=${p} and recipient=${u.uid} and kind='callEnd'
   and created>now()-interval '60 seconds' and (not staff or ${!me.worker}) limit 16`:undefined;
 const [directCount]=staff?[]:await sql`select count(*)::int as n from sijil.inbox i join sijil.direct_threads t on t.id=i.direct_id
   where i.org=${u.org} and i.project=${p} and i.recipient=${u.uid} and i.kind='chat' and i.read_at is null
   and (case when t.admin_id=${u.uid} then t.member_id else t.admin_id end)=any(${members.map(m=>m.uid)}::uuid[])`;
 return {directUnread:directCount?.n??0,endedCalls:ended?.map(x=>x.meeting),tools:true,pins,admin:!me.worker&&!me.supervisor,rings,participants:active?.participants??0,members:roster,typing,recording,quiet:quiet.has(u.uid),meeting:active?.meeting,canStart,callActive:!!active,readers,photos,deviceNotices,project:p,username:u.name,unread:count.n,chatUnread:chat.n,messages,notices,memberCount:members.length};
}
export async function publishNotices(sql,db,u,delta){
 const event=delta.audit.at(-1);if(!event?.project)return;
 const p=db.projects.find(x=>x.id===event.project);if(!p)return;
 const users=await eligible(sql,u.org,p.id);
 const who=users.find(x=>x.uid===u.uid)?.name??p.owner??"المدير";
 const currency=p.currency??"د.ع";
 const seen=new Set();
 async function add(m,kind,title,body){
   if(!m||m.uid===u.uid)return;
   await sql`insert into sijil.inbox(org,project,recipient,kind,title,body) values(${u.org},${p.id},${m.uid},${kind},${title},${body})`;
   seen.add(m.uid);
 }
 for(const e of delta.entries){
   if(!e.worker||e.project!==p.id||e.version!==event.version)continue;
   const m=users.find(x=>x.worker===e.worker);if(!m)continue;
   const money=fmt(e.amount)+" "+currency;
   const type=e.kind==="payment"?(e.type==="سلفة"?"سلفة جديدة":"دفعة أجر"):e.kind==="attendance"?"تسجيل يومية":e.kind==="return"?"إرجاع مبلغ":"تعديل الحساب";
   const detail=e.kind==="attendance"?`${e.state??""} • الأجر ${e.pending?"بانتظار التسعير":money}`:money;
   await add(m,e.kind,type,`${who} • ${p.name}\n${detail}\nالتاريخ: ${e.date}`);
 }
 for(const r of delta.requests){
   const m=users.find(x=>x.worker===r.worker);
   const label=r.type==="advance"?"سلفة":r.type==="correction"?"تصحيح اليومية":"طلب";
   const detail=`${label} • ${r.status}${r.amount?" • "+fmt(r.amount)+" "+currency:""}\n${r.date}`;
   if(u.worker){for(const manager of users.filter(x=>!x.worker))await add(manager,"request",`طلب من ${who}`,detail);}
   else if(!seen.has(m?.uid))await add(m,"request","تحديث طلبك",`${who} • ${detail}`);
 }
 const target=event.worker??event.after?.worker??(event.action==="editWorker"?event.after?.id:null);
 if(target&&!u.worker){
   const m=users.find(x=>x.worker===target);
   if(m&&!seen.has(m.uid)){
     const label=({setTerms:"تغيير شروط الأجر",editWorker:"تحديث الملف الشخصي",calendar:"تحديث جدول الدوام",priceAttendance:"تصحيح أجر اليومية"})[event.action]??"تحديث بياناتك";
     await add(m,"profile",label,`${who} • تم تحديث حسابك في ${p.name} بتاريخ ${event.date}`);
   }
 }
}
