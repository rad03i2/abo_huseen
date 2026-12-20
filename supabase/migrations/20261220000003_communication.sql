begin;
create table sijil.chat_messages(
 seq bigint generated always as identity primary key,
 org uuid not null, project uuid not null, sender uuid not null references sijil.memberships(uid),
 client_key text not null check(length(client_key) between 1 and 100),
 name text not null, code text, worker uuid, message text not null check(length(message) between 1 and 2000),
 created timestamptz not null default now(),
 foreign key(org,project) references sijil.projects(org,id),
 unique(sender,client_key)
);
create index chat_project_seq on sijil.chat_messages(org,project,seq desc);
create table sijil.chat_reads(
 org uuid not null,project uuid not null,recipient uuid not null references sijil.memberships(uid),
 last_seq bigint not null default 0,
 primary key(org,project,recipient),foreign key(org,project) references sijil.projects(org,id)
);
create table sijil.inbox(
 seq bigint generated always as identity primary key,
 org uuid not null,project uuid not null,recipient uuid not null references sijil.memberships(uid),
 kind text not null,title text not null,body text not null,chat_seq bigint,
 created timestamptz not null default now(),read_at timestamptz,
 foreign key(org,project) references sijil.projects(org,id)
);
create index inbox_recipient_seq on sijil.inbox(org,project,recipient,seq desc);
create index inbox_unread on sijil.inbox(org,project,recipient) where read_at is null;
alter table sijil.chat_messages enable row level security;
alter table sijil.chat_reads enable row level security;
alter table sijil.inbox enable row level security;
revoke all on sijil.chat_messages,sijil.chat_reads,sijil.inbox from public,anon,authenticated;
revoke all on sequence sijil.chat_messages_seq_seq,sijil.inbox_seq_seq from public,anon,authenticated;
commit;
