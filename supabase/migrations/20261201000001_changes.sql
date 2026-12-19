begin;
-- Only opaque invalidations are published. The ledger stays private.
create table public.sijil_changes(
 recipient uuid primary key references sijil.memberships(uid),
 nonce uuid not null default gen_random_uuid()
);
alter table public.sijil_changes enable row level security;
revoke all on public.sijil_changes from public,anon,authenticated;
grant select on public.sijil_changes to authenticated;
create function sijil.active_session() returns boolean
language sql stable security definer set search_path='' as $$
 select exists(
 select 1 from sijil.memberships m
 cross join lateral jsonb_array_elements(m.security_state->'sessions') s
 where m.uid=auth.uid() and not m.disabled and not (m.security_state ? 'activation')
 and s->>'session' = auth.jwt()->>'session_id'
 and (s->>'expires')::bigint > extract(epoch from now())*1000)
$$;
revoke all on function sijil.active_session() from public;
grant execute on function sijil.active_session() to authenticated;
create policy own_invalidations on public.sijil_changes for select to authenticated
 using (recipient=(select auth.uid()) and (select sijil.active_session()));
create function sijil.notify_changes() returns trigger
language plpgsql security invoker set search_path='' as $$
begin
 insert into public.sijil_changes(recipient)
 select m.uid from sijil.memberships m
 where m.org=new.org and not m.disabled and (m.worker is null or
 exists(select 1 from sijil.assignments a where a.org=m.org and a.worker=m.worker and a.project=new.project))
 on conflict(recipient) do update set nonce=gen_random_uuid();
 return new;
end $$;
revoke all on function sijil.notify_changes() from public,anon,authenticated;
create trigger notify_changes after insert on sijil.audit_events
 for each row execute function sijil.notify_changes();
do $$ begin
 if exists(select 1 from pg_publication where pubname='supabase_realtime') then
 alter publication supabase_realtime add table public.sijil_changes;
 end if;
end $$;
commit;
