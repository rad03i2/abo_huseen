import { check } from "./rules.mjs";

const cleanId = (x) =>
  typeof x === "string" &&
  /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i.test(x);

// user and sessionId come only from service.mjs after Auth verification.
export async function deviceAction(sql, user, sessionId, action, args) {
  check(cleanId(sessionId), "أعد تسجيل الدخول لربط الإشعارات");
  if (action === "pushDisable") {
    await sql`delete from sijil.push_devices where recipient=${user.uid} and session_id=${sessionId}`;
    return { enabled: false };
  }
  if (action === "pushNotice") {
    check(
      cleanId(args.binding) && Number.isSafeInteger(args.seq) && args.seq > 0,
    );
    const [notice] = await sql`
      select i.title,i.body,i.kind,i.direct_id as direct,i.meeting,i.project,i.staff,i.chat_seq::float8 as "chatSeq",
        greatest(0,ceil(extract(epoch from i.created+interval '40 seconds'-now())))::int as remaining
      from sijil.inbox i
      join sijil.push_devices d on i.recipient=d.recipient
      join sijil.memberships m on m.uid=i.recipient and m.org=i.org
      where d.binding=${args.binding} and d.session_id=${sessionId} and i.recipient=${user.uid}
        and i.org=${user.org} and i.seq=${args.seq} and i.read_at is null
        and (not i.staff or m.worker is null)
        and (i.direct_id is null or (${args.privateCapable===true} and exists (
          select from sijil.direct_threads t join sijil.memberships a on a.org=t.org and a.uid=t.admin_id
          join sijil.memberships w on w.org=t.org and w.uid=t.member_id
          join sijil.assignments x on x.org=t.org and x.project=t.project and x.worker=w.worker
          join sijil.workers b on b.org=t.org and b.id=w.worker
          where t.id=i.direct_id and t.org=i.org and t.project=i.project and i.recipient in (t.admin_id,t.member_id)
          and not a.disabled and not w.disabled and a.worker is null and coalesce(b.body->>'archived','false')<>'true'
          and not (a.security_state ? 'activation' or w.security_state ? 'activation')
          and (not (a.security_state ? 'supervisor') or (a.security_state->'sites') ? t.project::text))))
        and (i.kind not in ('chat','call') or exists(select from sijil.projects p where p.org=i.org and p.id=i.project and coalesce(p.body->>'archived','false')<>'true'))
        and (i.kind<>'call' or (i.created>now()-interval '40 seconds' and exists (
          select from sijil.voice_members v where v.meeting=i.meeting and v.host and v.updated>now()-interval '35 seconds')))
        and (not (m.security_state ? 'supervisor') or (m.security_state->'sites') ? i.project::text)
       and (m.worker is null or exists (
          select from sijil.assignments a join sijil.workers w on w.org=a.org and w.id=a.worker
          where a.org=i.org and a.project=i.project and a.worker=m.worker
          and coalesce(w.body->>'archived','false')<>'true'))`;
    if(notice?.kind==="chat" && args.roomContext===true)return {notice};
    if(notice && !notice.meeting)return {notice:{title:notice.title,body:notice.body}};
    return { notice: notice || null };
  }
  const token = args.token;
  check(
    action === "pushRegister" &&
      typeof token === "string" &&
      /^[A-Za-z0-9:_.-]{32,1024}$/.test(token),
    "تعذر تسجيل هذا الجهاز للإشعارات",
  );
  // Reassign an installation on a shared phone without carrying over its old jobs.
  await sql`delete from sijil.push_devices where token=${token}
    and (recipient<>${user.uid} or session_id<>${sessionId})`;
  const [device] =
    await sql`insert into sijil.push_devices(recipient,session_id,token)
    values(${user.uid},${sessionId},${token})
    on conflict(recipient,session_id) do update set token=excluded.token,renewed=now()
    returning binding`;
  return { binding: device.binding };
}

export function envelope(row) {
  // A notification payload bypasses onMessageReceived in the background.
  // Wake the native receiver for chat so it can authenticate before display.
  const message = {
    token: row.token,
    android: {
      priority: "HIGH",
      ttl: "300s",
      restricted_package_name: row.manager
        ? "iq.sijil.manager"
        : "iq.sijil.worker",
    },
    data: { binding: row.binding, seq: String(row.notice) },
  };
  if (row.kind === "call" || row.kind === "callEnd") {
    message.android.ttl="40s";
  } else if (row.kind !== "chat") {
    message.notification = {
      title: "إشعار جديد من سِجلّ",
      body: "افتح التطبيق للاطلاع على التفاصيل",
    };
    message.android.notification = {
      channel_id: "sijil_updates_v3",
      icon: "sijil_notification",
      sound: "notification",
      tag: "sijil-" + row.notice,
      visibility: "PRIVATE",
      notification_priority: "PRIORITY_HIGH",
      default_vibrate_timings: true,
    };
  }
  return { message };
}

export async function dispatch(sql, send, wake = (_seconds) => {}) {
  // No DB locks during external I/O. Expired leases permit another run after
  // edge worker shutdown. The Android receiver also deduplicates by notice.
  const jobs = await sql`with chosen as (
    select j.notice,j.binding,d.token,i.kind,m.worker is null as manager,
      (i.read_at is null and i.created>now()-interval '24 hours'
       and (i.kind not in ('call','callEnd') or i.created>now()-interval '40 seconds')
       and (i.kind<>'call' or exists(select from sijil.voice_members v
          where v.meeting=i.meeting and v.host and v.updated>now()-interval '35 seconds'))
       and i.recipient=d.recipient and not m.disabled and not (m.security_state ? 'activation')
       and exists(select from jsonb_array_elements(m.security_state->'sessions') s
          where s->>'session'=d.session_id::text
          and greatest((s->>'expires')::bigint,(s->>'renewableUntil')::bigint)>extract(epoch from now())*1000)
       and (not (m.security_state ? 'supervisor') or (m.security_state->'sites') ? i.project::text)
       and (m.worker is null or exists(
          select from sijil.assignments a join sijil.workers w on w.org=a.org and w.id=a.worker
          where a.org=i.org and a.project=i.project and a.worker=m.worker
            and coalesce(w.body->>'archived','false')<>'true'))) as allowed
    from sijil.push_jobs j join sijil.inbox i on i.seq=j.notice
    join sijil.push_devices d on d.binding=j.binding
    join sijil.memberships m on m.uid=d.recipient and m.org=i.org
    where j.due<=now()
    order by (i.kind in ('call','callEnd') and i.created>now()-interval '40 seconds') desc, j.due,j.notice limit 20 for update of j skip locked
  )
  update sijil.push_jobs j set due=now()+case when c.kind in ('call','callEnd') then interval '25 seconds' else interval '90 seconds' end,attempts=j.attempts+1
  from chosen c where j.binding=c.binding and j.notice=c.notice
  returning j.notice,j.binding,j.attempts,c.token,c.kind,c.manager,c.allowed`;
  const work = async (row) => {
    let result = "skip";
    if (row.allowed && row.attempts <= 8) {
      try {
        result = await send(envelope(row));
      } catch {
        result = "retry";
      }
    }
    if (result === "unregistered") {
      await sql`delete from sijil.push_devices where binding=${row.binding} and token=${row.token}`;
      // A concurrent token rotation leaves the job intact for the new token.
    } else if (["retry","backoff"].includes(result) && ["call","callEnd"].includes(row.kind)) {
      // Never replay ringing after expiry. Recheck membership and the host on
      // every retry. A quota or Retry-After response outlasts our ring budget.
      if (result === "retry" && row.attempts < 3) {
        const seconds = 10 + Math.floor(Math.random()*3);
        await sql`update sijil.push_jobs set due=now()+${seconds}::int * interval '1 second'
          where binding=${row.binding} and notice=${row.notice} and attempts=${row.attempts}`;
        wake(seconds);
      } else {
        await sql`delete from sijil.push_jobs where binding=${row.binding} and notice=${row.notice}
          and attempts=${row.attempts}`;
      }
    } else if (["retry","backoff"].includes(result) && row.attempts < 8) {
      const seconds =
        Math.min(3600, 60 * 2 ** (row.attempts - 1)) +
        Math.floor(Math.random() * 20);
      await sql`update sijil.push_jobs set due=now() + ${seconds}::int * interval '1 second'
        where binding=${row.binding} and notice=${row.notice} and attempts=${row.attempts}`;
    } else {
      await sql`delete from sijil.push_jobs where binding=${row.binding} and notice=${row.notice}
        and attempts=${row.attempts}`;
    }
  };
  // UPDATE RETURNING does not preserve the order of the chosen CTE.
  const urgent = row => Number(["call","callEnd"].includes(row.kind));
  jobs.sort((a,b) => urgent(b) - urgent(a));
  for (let n = 0; n < jobs.length; n += 5)
    await Promise.all(jobs.slice(n, n + 5).map(work));
  return jobs.length;
}
