begin;
create table sijil.call_grants(
 org uuid not null, project uuid not null, account uuid not null,
 granted_by uuid not null, granted_at timestamptz not null default now(),
 primary key(org,project,account),
 foreign key(org,project) references sijil.projects(org,id) on delete cascade,
 foreign key(org,account) references sijil.memberships(org,uid) on delete cascade,
 foreign key(org,granted_by) references sijil.memberships(org,uid) on delete cascade
);
alter table sijil.call_grants enable row level security;
revoke all on sijil.call_grants from public, anon, authenticated;
commit;
