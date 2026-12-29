begin;
alter table sijil.voice_members
 add column meeting uuid,
 add column host boolean not null default false,
 add column silenced boolean not null default false,
 add column video boolean not null default false;
create unique index voice_host on sijil.voice_members(org,project,staff) where host;
alter table sijil.chat_messages add column meeting uuid;
alter table sijil.inbox add column meeting uuid, add column staff boolean not null default false;
create index inbox_meeting on sijil.inbox(meeting) where meeting is not null;
create table sijil.room_state (
 org uuid not null, project uuid not null, staff boolean not null, account uuid not null,
 quiet boolean not null default false, typing_until timestamptz, muted_meeting uuid,
 primary key(org,project,staff,account),
 foreign key(org,project) references sijil.projects(org,id) on delete cascade,
 foreign key(org,account) references sijil.memberships(org,uid) on delete cascade
);
alter table sijil.room_state enable row level security;
revoke all on sijil.room_state from public,anon,authenticated;
commit;
