begin;
alter table sijil.room_state add column quiet_until timestamptz, add column recording boolean not null default false;
alter table sijil.chat_messages add column mention_targets jsonb, add column everyone boolean not null default false;
alter table sijil.voice_members add column attempt text, add column raised timestamptz,
 add column gesture text, add column gesture_until timestamptz;
alter table sijil.chat_messages add column revision int not null default 1,
 add column removed boolean not null default false, add column pinned_until timestamptz,
 add column confirm_read boolean not null default false, add column activity jsonb,
 add column ended_at timestamptz;
create index chat_meetings on sijil.chat_messages(meeting) where meeting is not null;
create index chat_pinned on sijil.chat_messages(org,project,staff,pinned_until) where pinned_until is not null;
alter table sijil.chat_reactions drop constraint chat_reactions_reaction_check;
alter table sijil.chat_reactions add constraint chat_reactions_reaction_check check(reaction in ('👍','❤️','😂','👏','😮','😢','✅','👀','🛠️','🙏','⚠️'));
create table sijil.group_marks(
 message bigint not null references sijil.chat_messages(seq) on delete cascade,
 actor uuid not null references sijil.memberships(uid) on delete cascade,
 kind text not null check(kind in ('save','hide','ack','vote','report','task','return')),
 revision int not null, value text not null default '', changed timestamptz not null default now(),
 primary key(message,actor,kind,revision)
);
create index marks_by_user on sijil.group_marks(actor,kind,message);
alter table sijil.group_marks enable row level security;
revoke all on sijil.group_marks from public,anon,authenticated;
commit;
