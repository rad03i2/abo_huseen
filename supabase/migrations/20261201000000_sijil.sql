begin;
create schema sijil;
revoke all on schema sijil from public, anon, authenticated;
create table sijil.organizations(
 id uuid primary key default gen_random_uuid(),
 name text not null, version bigint not null default 0
);
create table sijil.projects(
 org uuid references sijil.organizations, id uuid, body jsonb not null,
 primary key(org,id));
create table sijil.workers(
 org uuid references sijil.organizations, id uuid, body jsonb not null,
 primary key(org,id));
create table sijil.assignments(
 org uuid, project uuid, worker uuid, primary key(org,project,worker),
 foreign key(org,project) references sijil.projects,
 foreign key(org,worker) references sijil.workers);
create table sijil.memberships(
 uid uuid primary key references auth.users(id), org uuid not null references sijil.organizations,
 username text not null unique check(username=lower(trim(username)) and length(username)>0),
 worker uuid, disabled boolean not null default false,
 security_state jsonb not null default '{"attempts":0,"sessions":[]}',
 unique(org,worker),unique(org,uid),foreign key(org,worker) references sijil.workers);
create table sijil.ledger_entries(
 org uuid, project uuid, id uuid, worker uuid, kind text not null,
 effective date not null, created timestamptz not null, amount bigint not null,
 version bigint not null, body jsonb not null,
 job uuid,receipt uuid, reversal uuid,
 primary key(org,project,id), unique(org,project,reversal),
 foreign key(org,project) references sijil.projects,
 foreign key(org,project,worker) references sijil.assignments,
 foreign key(org,project,job) references sijil.ledger_entries deferrable initially deferred,
 foreign key(org,project,receipt) references sijil.ledger_entries deferrable initially deferred,
 foreign key(org,project,reversal) references sijil.ledger_entries deferrable initially deferred,
 check(case kind when 'receipt' then amount < 0 when 'payment' then amount<0 and worker is not null
 when 'return' then amount>0 and worker is not null when 'refund' then amount>0 and receipt is not null
 when 'attendance' then worker is not null and amount>=0
 when 'work' then (body->>'qty')::bigint>0 and amount>=0
 when 'allocation' then job is not null and receipt is not null and amount=0 and (body->>'value')::bigint<>0
 else kind in ('opening','plan','reverse','adjust') end));
create unique index one_day on sijil.ledger_entries(org,worker,effective) where kind='attendance' and body->>'void' is null and (body->>'secondary') is distinct from 'true';
create unique index one_project_day on sijil.ledger_entries(org,project,worker,effective) where kind='attendance' and body->>'void' is null;
create index statement_order on sijil.ledger_entries(org,project,effective,version,id);
create index personal_order on sijil.ledger_entries(org,worker,effective,version,id);
create index category_order on sijil.ledger_entries(org,project,(body->>'cat'),effective);
create index allocation_lookup on sijil.ledger_entries(org,project,receipt);
create table sijil.worker_requests(
 org uuid,project uuid,worker uuid not null,id uuid,body jsonb not null,
 primary key(org,id),foreign key(org,project,worker) references sijil.assignments);
create table sijil.period_closures(
 org uuid,project uuid,id uuid,body jsonb not null,
 primary key(org,id),foreign key(org,project) references sijil.projects);
create table sijil.audit_events(
 org uuid,project uuid,id uuid,actor uuid not null,body jsonb not null,
 primary key(org,id),foreign key(org,project) references sijil.projects,
 foreign key(org,actor) references sijil.memberships(org,uid));
create table sijil.operation_keys(
 org uuid,actor uuid,key text,fingerprint text not null,result jsonb not null,
 primary key(org,actor,key),foreign key(org,actor) references sijil.memberships(org,uid));
do $$ declare t text; begin
 for t in select tablename from pg_tables where schemaname='sijil' loop
 execute format('alter table sijil.%I enable row level security',t);
 end loop;
end $$;
-- Only the private Edge transaction can call this. The lock spans validation,
-- version checking, posting and recording the idempotency result.
create function sijil.post(o uuid,u uuid,expected bigint,k text,f text,res jsonb,delta jsonb)
returns void language plpgsql security invoker set search_path='' as $$
declare x jsonb; person uuid;
begin
 select worker into strict person from sijil.memberships where org=o and uid=u and not disabled for update;
 update sijil.organizations set version=version+1 where id=o and version=expected;
 if not found then raise exception 'version conflict'; end if;
 if person is not null and (
 jsonb_array_length(delta->'projects')+jsonb_array_length(delta->'workers')+
 jsonb_array_length(delta->'entries')+jsonb_array_length(delta->'closures')>0)
 then raise exception 'manager only'; end if;
 for x in select value from jsonb_array_elements(delta->'workers') loop
 insert into sijil.workers values(o,(x->>'id')::uuid,x)
 on conflict(org,id) do update set body=excluded.body;
 end loop;
 for x in select value from jsonb_array_elements(delta->'projects') loop
 insert into sijil.projects values(o,(x->>'id')::uuid,x)
 on conflict(org,id) do update set body=excluded.body;
 insert into sijil.assignments select o,(x->>'id')::uuid,value::uuid from jsonb_array_elements_text(x->'members') on conflict do nothing;
 end loop;
 for x in select value from jsonb_array_elements(delta->'entries') loop
 insert into sijil.ledger_entries values(o,(x->>'project')::uuid,(x->>'id')::uuid,(x->>'worker')::uuid,
 x->>'kind',(x->>'date')::date,(x->>'created')::timestamptz,(x->>'amount')::bigint,(x->>'version')::bigint,x,
 (x->>'job')::uuid,(x->>'receipt')::uuid,(x->>'reverse')::uuid)
 on conflict(org,project,id) do update set body=excluded.body,amount=excluded.amount;
 end loop;
 for x in select value from jsonb_array_elements(delta->'requests') loop
 if person is not null and (x->>'worker')::uuid is distinct from person then raise exception 'owner';end if;
 insert into sijil.worker_requests values(o,(x->>'project')::uuid,(x->>'worker')::uuid,(x->>'id')::uuid,x)
 on conflict(org,id) do update set body=excluded.body;
 end loop;
 for x in select value from jsonb_array_elements(delta->'closures') loop
 insert into sijil.period_closures values(o,(x->>'project')::uuid,(x->>'id')::uuid,x)
 on conflict(org,id) do update set body=excluded.body;
 end loop;
 insert into sijil.audit_events select o,(value->>'project')::uuid,(value->>'id')::uuid,u,value from jsonb_array_elements(delta->'audit');
 insert into sijil.operation_keys values(o,u,k,f,res);
end $$;
revoke all on all tables in schema sijil from public,anon,authenticated;
revoke all on all functions in schema sijil from public,anon,authenticated;
commit;
