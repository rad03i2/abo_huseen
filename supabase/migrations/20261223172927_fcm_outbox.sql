begin;
-- No PostgREST access. One active FCM installation per authenticated session.
create table sijil.push_devices (
  binding uuid primary key default gen_random_uuid(),
  recipient uuid not null references sijil.memberships(uid) on delete cascade,
  session_id uuid not null,
  token text unique not null check(length(token) between 32 and 1024),
  renewed timestamptz not null default now(),
  unique(recipient,session_id)
);
create table sijil.push_jobs (
  notice bigint references sijil.inbox(seq) on delete cascade,
  binding uuid references sijil.push_devices(binding) on delete cascade,
  due timestamptz not null default now(),
  attempts smallint not null default 0,
  primary key(notice,binding)
);
create index push_jobs_due on sijil.push_jobs(due);
create index push_jobs_binding on sijil.push_jobs(binding);
alter table sijil.push_devices enable row level security;
alter table sijil.push_jobs enable row level security;
revoke all on sijil.push_devices,sijil.push_jobs from public,anon,authenticated;

-- Outbox rows roll back with the original transaction. No HTTP in a ledger write.
create function sijil.enqueue_notice() returns trigger language plpgsql
set search_path = '' as $$
begin
  insert into sijil.push_jobs(notice,binding)
    select new.seq, d.binding from sijil.push_devices d
    where d.recipient=new.recipient and new.read_at is null;
  return new;
end;
$$;
revoke execute on function sijil.enqueue_notice() from public,anon,authenticated;
create trigger enqueue_notice after insert on sijil.inbox
  for each row execute function sijil.enqueue_notice();

-- Revoke registrations and pending deliveries on logout, password resets,
-- account suspension and eviction from the five-session limit.
create function sijil.prune_devices() returns trigger language plpgsql
set search_path = '' as $$
begin
  delete from sijil.push_devices d where d.recipient=new.uid and
    (new.disabled or new.security_state ? 'activation' or not exists(
       select from jsonb_array_elements(new.security_state->'sessions') s
       where s->>'session'=d.session_id::text));
  return new;
end;
$$;
revoke execute on function sijil.prune_devices() from public,anon,authenticated;
create trigger prune_devices after update of disabled, security_state on sijil.memberships
  for each row execute function sijil.prune_devices();
commit;
