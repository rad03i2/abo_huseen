begin;
alter table sijil.chat_messages
 add column staff boolean not null default false,
 add column reply bigint references sijil.chat_messages(seq),
 add column mentions text[] not null default '{}',
 add column media_type text check(media_type in ('photo','voice')),
 add column media text check(length(media)<=880000),
 add constraint media_pair check((media is null)=(media_type is null));
create index chat_room_page on sijil.chat_messages(org,project,staff,seq desc);
create table sijil.chat_reactions(
 message bigint not null references sijil.chat_messages(seq) on delete cascade,
 actor uuid not null references sijil.memberships(uid),
 reaction text not null check(reaction in ('👍','❤️','😂','👏','😮','😢')),
 primary key(message,actor)
);
create table sijil.staff_reads(
 org uuid not null, project uuid not null, recipient uuid not null references sijil.memberships(uid),
 last_seq bigint not null default 0, primary key(org,project,recipient),
 foreign key(org,project) references sijil.projects(org,id)
);
create table sijil.pin_requests(
 id uuid primary key default gen_random_uuid(),
 org uuid not null,project uuid not null, requester uuid not null references sijil.memberships(uid),
 device text not null, created timestamptz not null default now(),
 verifier text, attempts int not null default 0, expires timestamptz,
 unique(requester,device), foreign key(org,project) references sijil.projects(org,id)
);
alter table sijil.chat_reactions enable row level security;
alter table sijil.staff_reads enable row level security;
alter table sijil.pin_requests enable row level security;
revoke all on sijil.chat_reactions,sijil.staff_reads,sijil.pin_requests from public,anon,authenticated;
create table sijil.voice_members(
 endpoint uuid primary key default gen_random_uuid(),
 org uuid not null, project uuid not null, staff boolean not null,
 account uuid not null references sijil.memberships(uid),
 updated timestamptz not null default now(), muted boolean not null default false,
 unique(org,project,staff,account),foreign key(org,project) references sijil.projects(org,id)
);
create table sijil.voice_signals(
 seq bigint generated always as identity primary key,
 source uuid not null references sijil.voice_members(endpoint) on delete cascade,
 destination uuid not null references sijil.voice_members(endpoint) on delete cascade,
 packet jsonb not null, nonce text not null,
 created timestamptz not null default now(), unique(source,nonce)
);
create index voice_incoming on sijil.voice_signals(destination,seq);
create index voice_expire on sijil.voice_members(updated);
alter table sijil.voice_members enable row level security;
alter table sijil.voice_signals enable row level security;
revoke all on sijil.voice_members,sijil.voice_signals from public,anon,authenticated;
revoke all on sequence sijil.voice_signals_seq_seq from public,anon,authenticated;
commit;
