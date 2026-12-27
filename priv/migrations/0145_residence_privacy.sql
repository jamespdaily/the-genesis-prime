-- Who may enter a home: the client's own set, 0 Public, 1 NeighborsOnly, 2 RoommatesOnly and
-- 3 Private (message 0x00C9). The index holds the public homes, which the list of random homes
-- is picked from.
alter table "character".residence
  add column privacy smallint not null default 0,
  add constraint residence_privacy_is_named_by_the_client check (privacy between 0 and 3);

create index residence_open on "character".residence (residence_id) where privacy = 0;

comment on column "character".residence.privacy is
  'Who may enter the home, the client''s level: 0 everyone, 1 neighbours, 2 roommates, 3 only the owner.';
