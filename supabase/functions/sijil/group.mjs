import {check} from "./rules.mjs";
const norm=x=>x.replace(/[أإآٱ]/g,"ا").replace(/[ـً-ٰٟ]/g,"").replace(/ة/g,"ه").replace(/[٠-٩]/g,v=>String(v.charCodeAt(0)-1632)).toLowerCase();
const validText=(v,n)=>typeof v==="string"&&v.trim()&&v.length<=n;
export async function groupTools(sql,u,p,staff,me,members,key,a,invalidate){
 const admin=!me.worker&&!me.supervisor, task=a.task;
 const ids=members.map(x=>x.uid);
 if(task==="find"){
   const f=a.filter??"all", text=typeof a.text==="string"?a.text.trim().slice(0,120):"";
   const before=Number.isSafeInteger(a.before)&&a.before>0?a.before:Number.MAX_SAFE_INTEGER;
   const source=Number.isSafeInteger(a.source)?a.source:0;
   const user=members.find(m=>key(m)===a.author);
   if(a.author)check(user,"العضو غير متاح");
   const list=await sql`select m.seq::float8 as seq,m.message,m.name,m.created::text,m.revision,m.media_type as "mediaType",m.meeting,
     m.activity,m.sender=${me.uid} as mine,m.pinned_until>now() as pinned,m.confirm_read as ack,
     exists(select 1 from sijil.group_marks k where k.message=m.seq and k.kind='save' and k.actor=${u.uid}) as saved
     from sijil.chat_messages m where m.org=${u.org} and m.project=${p} and m.staff=${staff} and m.seq<${before} and not m.removed
     and (${user?.uid??null}::uuid is null or m.sender=${user?.uid??null}::uuid)
     and (${source}=0 or m.reply=${source} or m.seq=${source})
     and (${a.seqOnly??0}::bigint=0 or m.seq=${a.seqOnly??0}::bigint)
     and (${text===""} or case when ${a.literal===true} then strpos(m.message,${text})>0 else
       strpos(lower(translate(regexp_replace(m.message,'[ـً-ٰٟ]','','g'),'أإآٱة٠١٢٣٤٥٦٧٨٩','ااااه0123456789')),${norm(text)})>0 end)
     and (${!a.day} or (m.created at time zone 'Asia/Baghdad')::date=${a.day||null}::date)
     and (case ${f}
      when 'saved' then exists(select from sijil.group_marks b where b.message=m.seq and b.actor=${u.uid} and b.kind='save')
      when 'return' then exists(select from sijil.group_marks b where b.message=m.seq and b.actor=${u.uid} and b.kind='return')
      when 'pinned' then m.pinned_until>now()
      when 'links' then m.message~*'https?://'
      when 'calls' then m.meeting is not null
      when 'activities' then m.activity is not null
      when 'mentions' then m.everyone or (m.mention_targets is null and ${me.name}=any(m.mentions))
          or exists(select from jsonb_array_elements(m.mention_targets) t where t->>'key'=${key(me)})
      when 'photo' then m.media_type='photo'
      when 'voice' then m.media_type='voice'
      when 'reports' then ${admin} and exists(select from sijil.group_marks b where b.message=m.seq and b.kind='report')
      else true end)
     and not exists(select from sijil.group_marks b where b.message=m.seq and b.actor=${u.uid} and b.kind='hide')
     order by m.seq desc limit 40`;
   if(list.length){
     const marks=await sql`select message::float8 as seq,actor,kind,value,revision from sijil.group_marks where message=any(${list.map(x=>x.seq)}::bigint[]) and kind in ('ack','vote','task')`;
     for(const msg of list){
       const valid=marks.filter(m=>m.seq===msg.seq&&m.revision===msg.revision&&ids.includes(m.actor));
       const acks=valid.filter(m=>m.kind==="ack");
       if(admin){msg.acks=acks.length;msg.confirmed=acks.map(v=>members.find(m=>m.uid===v.actor).name);}
       msg.confirmedByMe=acks.some(m=>m.actor===me.uid);
       if(msg.activity){
         const votes=valid.filter(x=>x.kind==="vote");
         msg.counts=msg.activity.options.map((_,i)=>votes.filter(m=>m.value.split(",").includes(String(i))).length);
         msg.selection=votes.find(x=>x.actor===me.uid)?.value;
         msg.state=valid.find(x=>x.kind==="task")?.value??"مطلوب";
         msg.assigned=msg.activity.assignee===key(me);
         msg.closed=Date.now()>=msg.activity.until;
       }
     }
   }
   return {results:list};
 }
 check(Number.isSafeInteger(a.seq)&&a.seq>0);
 await sql`select pg_advisory_xact_lock(hashtext(${p+":tools:"+staff}))`;
 const [m]=await sql`select *,created>now()-interval '15 minutes' as editable from sijil.chat_messages where org=${u.org} and project=${p} and staff=${staff} and seq=${a.seq} for update`;
 check(m&&!m.removed,"الرسالة غير متاحة");
 const write=!["save","return","hide","report","ack"].includes(task);
 if(write){
   const [quiet]=await sql`select quiet and (quiet_until is null or quiet_until>now()) as quiet from sijil.room_state where project=${p} and org=${u.org} and staff=${staff} and account=${u.uid}`;
   check(!quiet?.quiet,"يمكنك القراءة فقط");
 }
 if(!["save","return","hide","report"].includes(task))check(m.revision===a.revision,"تغيّرت الرسالة، افتحها مجددًا");
 const mark=async(kind,value="",revision=m.revision)=>sql`insert into sijil.group_marks(message,actor,kind,value,revision) values(${a.seq},${u.uid},${kind},${value},${revision})
  on conflict(message,actor,kind,revision) do update set value=excluded.value,changed=now() where sijil.group_marks.value<>excluded.value`;
 if(["save","return","hide","report"].includes(task)){
    if(task==="report")check(!admin&&members.some(x=>!x.supervisor&&!x.worker&&x.uid!==m.sender),"لا يوجد مسؤول متاح للبلاغ");
    if(a.enabled===false)await sql`delete from sijil.group_marks where actor=${u.uid} and kind=${task} and message=${a.seq}`;
    else await mark(task,"",0);
    return {ok:true};
 }
 check(!m.meeting,"لا يمكن تغيير حدث اتصال");
 if(task==="edit"){
    check(m.sender===u.uid && m.editable && !m.activity && validText(a.text,2000),"التعديل متاح لصاحب الرسالة أول ١٥ دقيقة");
    await sql`update sijil.chat_messages set message=${a.text},revision=revision+1,mentions='{}',mention_targets=null where seq=${a.seq}`;
    await sql`update sijil.inbox set body=${a.text} where org=${u.org} and project=${p} and chat_seq=${a.seq}`;
 }else if(task==="delete"){
    check(m.sender===u.uid||admin,"لا تملك حق الحذف");
    await sql`update sijil.chat_messages set message='حُذفت الرسالة',removed=true,media=null,media_type=null,mentions='{}',mention_targets=null,reply=null,activity=null,pinned_until=null,confirm_read=false,revision=revision+1 where seq=${a.seq}`;
    await sql`update sijil.inbox set read_at=now(),body='حُذفت الرسالة' where chat_seq=${a.seq}`;
    await sql`delete from sijil.chat_reactions where message=${a.seq}`;
    await sql`delete from sijil.group_marks where message=${a.seq} and kind<>'ack'`;
 }else if(task==="pin"){
    check(admin,"للمدير فقط");
    const [n]=await sql`select count(*)::int as n from sijil.chat_messages where org=${u.org} and project=${p} and staff=${staff} and pinned_until>now() and seq<>${a.seq}`;
    check(a.enabled===false||n.n<3,"ألغِ تثبيت رسالة أولاً");
    const days=a.enabled===false?0:[1,7].includes(a.days)?a.days:0;
    await sql`update sijil.chat_messages set pinned_until=case when ${a.enabled===false} then null when ${days}=0 then 'infinity'::timestamptz else now()+${days}*interval '1 day' end,confirm_read=${a.enabled!==false&&a.ack===true} where seq=${a.seq}`;
 }else if(task==="ack"){
    const [x]=await sql`select 1 from sijil.chat_messages where seq=${a.seq} and pinned_until>now() and confirm_read`;
    check(x,"انتهى طلب التأكيد");
    await mark("ack");
 }else if(["poll","event","assign"].includes(task)){
    check(!m.activity&&admin,"للمدير فقط");
    const options=task==="event"?["سأحضر","لن أتمكّن","غير متأكد"]:task==="assign"?[]:a.options;
    if(task==="assign")check(members.some(x=>key(x)===a.assignee),"اختر مسؤولاً");
    else check(Array.isArray(options)&&options.length>=2&&options.length<=8&&options.every(v=>validText(v,75))&&new Set(options).size===options.length);
    check(Number.isInteger(a.hours)&&a.hours>0&&a.hours<=744);
    const activity={options,type:task,assignee:task==="assign"?a.assignee:null,multi:task==="poll"&&a.multi===true,until:Date.now()+3600000*a.hours};
    await sql`update sijil.chat_messages set activity=${JSON.stringify(activity)}::text::jsonb where seq=${a.seq}`;
 }else if(task==="vote"){
    const v=m.activity;
    check(v&&["event","poll"].includes(v.type)&&v.until>Date.now()&&typeof a.choice==="string"&&a.choice.length<=16,"انتهى التصويت");
    const choices=a.choice.split(",");
    check((v.multi||choices.length===1)&&new Set(choices).size===choices.length&&choices.every(x=>/^[0-7]$/.test(x)&&Number(x)<v.options.length));
    await mark("vote",a.choice);
 }else if(task==="task"){
    check(m.activity?.type==="assign"&&m.activity.assignee===key(me)&&["مطلوب","قيد التنفيذ","تم"].includes(a.value),"للمكلّف فقط");
    await mark("task",a.value);
 }else check(false,"إجراء غير متاح");
 await invalidate(sql,ids);
 return {ok:true};
}
