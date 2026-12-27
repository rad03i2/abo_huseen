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
export async function communicate(sql,u,q){
 const p=q.project, a=q.args??{};
 check(typeof p==="string" && /^[0-9a-f-]{36}$/i.test(p),"اختر المشروع أولاً");
 const split=a.splitInbox===true;
 const members=await eligible(sql,u.org,p);
 const me=members.find(x=>x.uid===u.uid);
 check(me,"لا صلاحية للمحادثة في هذا المشروع");
 if(q.action==="chatSend"){
   const message=typeof a.message==="string"?a.message.trim():"";
   const key=typeof a.key==="string"?a.key:"";
   check(message.length>0&&message.length<=2000&&key.length>0&&key.length<=100,"اكتب رسالة لا تتجاوز 2000 حرف");
   const [project]=await sql`select body from sijil.projects where org=${u.org} and id=${p}`;
   check(!project.body.archived,"المشروع مؤرشف");
   const [row]=await sql`insert into sijil.chat_messages(org,project,sender,client_key,name,code,worker,message)
    values(${u.org},${p},${u.uid},${key},${me.name},${me.code},${me.worker},${message})
    on conflict(sender,client_key) do nothing returning seq`;
   if(row){
     const recipients=members.filter(x=>x.uid!==u.uid);
     for(const m of recipients) await sql`insert into sijil.inbox(org,project,recipient,kind,title,body,chat_seq)
      values(${u.org},${p},${m.uid},'chat',${me.name+" • رسالة جديدة"},${message},${row.seq})`;
     await invalidate(sql,members.map(x=>x.uid));
   }else{
     const [old]=await sql`select project,message from sijil.chat_messages where sender=${u.uid} and client_key=${key}`;
     check(old?.project===p&&old.message===message,"مفتاح الرسالة مستخدم");
   }
 }
 if(q.action==="commRead"){
   const through=cap(a.through??a.seq);
   check(through<9007199254740991,"حدد الإشعار");
   await sql`update sijil.inbox set read_at=now() where org=${u.org} and project=${p} and recipient=${u.uid} and (${split}=false or kind<>'chat') and seq<=${through} and (${a.seq!=null}=false or seq=${through}) and read_at is null`;
 }
 if(q.action==="chatRead"){
   const through=cap(a.through);
   check(through<9007199254740991,"حدد آخر رسالة");
   const [last]=await sql`select coalesce(max(seq),0) as seq from sijil.chat_messages where org=${u.org} and project=${p} and seq<=${through}`;
   await sql`insert into sijil.chat_reads values(${u.org},${p},${u.uid},${last.seq}) on conflict(org,project,recipient) do update set last_seq=greatest(sijil.chat_reads.last_seq,excluded.last_seq)`;
   await sql`update sijil.inbox set read_at=now() where org=${u.org} and project=${p} and recipient=${u.uid} and chat_seq<=${last.seq} and read_at is null`;
 }
 const [count]=await sql`select count(*)::int as n from sijil.inbox where org=${u.org} and project=${p} and recipient=${u.uid} and (${split}=false or kind<>'chat') and read_at is null`;
 const [chat]=await sql`select count(*)::int as n from sijil.chat_messages where org=${u.org} and project=${p} and sender<>${u.uid} and seq>coalesce((select last_seq from sijil.chat_reads where org=${u.org} and project=${p} and recipient=${u.uid}),0)`;
 const messages=a.summary===true?[]:await sql`select seq::float8 as seq,name,code,worker as id,worker is null as manager,sender,sender=${u.uid} as mine,message,created::text
 from sijil.chat_messages where org=${u.org} and project=${p} and seq<${cap(a.beforeMessage)} order by seq desc limit 60`;
 const notices=await sql`select seq::float8 as seq,kind,title,body,created::text,read_at is not null as read
 from sijil.inbox where org=${u.org} and project=${p} and recipient=${u.uid} and (${split}=false or kind<>'chat') and seq<${cap(a.beforeNotice)} order by seq desc limit 60`;
 const deviceNotices=split&&!a.beforeMessage&&!a.beforeNotice?await sql`select seq::float8 as seq,kind,title,body,created::text,read_at is not null as read
 from sijil.inbox where org=${u.org} and project=${p} and recipient=${u.uid} order by seq desc limit 60`:undefined;
 if(split&& !me.worker)for(const notice of notices){
   if(notice.kind!=="request")continue;
   const match=members.filter(m=>m.worker&&notice.title==="طلب من "+m.name);
   if(match.length===1)notice.worker=match[0].worker;
 }
 const photos={};
 for(const msg of messages){
   const member=members.find(m=>m.uid===msg.sender);
   if(member?.supervisor)msg.supervisor=true;
   if(member?.photo){msg.portraitKey=member.uid;photos[member.uid]=member.photo;}
   delete msg.sender;
 }
 return {photos,deviceNotices,project:p,username:u.name,unread:count.n,chatUnread:chat.n,messages,notices,memberCount:members.length};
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
