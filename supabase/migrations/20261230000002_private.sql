begin;
create table sijil.direct_threads(
 id uuid primary key default gen_random_uuid(),
 org uuid not null, project uuid not null, admin_id uuid not null, member_id uuid not null,
 unique(org,project,admin_id,member_id), check(admin_id<>member_id),
 foreign key(org,project) references sijil.projects(org,id) on delete cascade,
 foreign key(org,admin_id) references sijil.memberships(org,uid) on delete cascade,
 foreign key(org,member_id) references sijil.memberships(org,uid) on delete cascade
);
create index direct_by_worker on sijil.direct_threads(org,project,member_id);
create table sijil.direct_messages(
 seq bigint generated always as identity primary key,
 thread uuid not null references sijil.direct_threads(id) on delete cascade,
 sender uuid not null references sijil.memberships(uid), client_key text not null,
 message text not null check(length(message) between 1 and 2000),
 meeting uuid, created timestamptz not null default now(),
 unique(sender,client_key)
);
create index direct_history on sijil.direct_messages(thread,seq desc);
alter table sijil.direct_threads enable row level security;
alter table sijil.direct_messages enable row level security;
revoke all on sijil.direct_threads,sijil.direct_messages from public,anon,authenticated;
revoke all on sequence sijil.direct_messages_seq_seq from public,anon,authenticated;
alter table sijil.inbox add column direct_id uuid references sijil.direct_threads(id) on delete cascade,
 add column direct_seq bigint references sijil.direct_messages(seq) on delete cascade;
create index direct_unread on sijil.inbox(recipient,direct_id,direct_seq) where direct_id is not null and read_at is null;
alter table sijil.voice_members add column direct_id uuid references sijil.direct_threads(id) on delete cascade;
-- Retain the existing one-seat-per-account rule. Give each pair a separate host slot.
create unique index voice_group_host on sijil.voice_members(org,project,staff) where host and direct_id is null;
create unique index voice_private_host on sijil.voice_members(direct_id) where host and direct_id is not null;
drop index sijil.voice_host;
commit;
