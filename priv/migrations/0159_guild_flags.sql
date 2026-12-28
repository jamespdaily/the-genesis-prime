-- A guild has a flags word, of which only the tax (1) is ever set: the server builds no
-- recruiting, mercenary or rename flag.

alter table "character".guild
  add column flags smallint not null default 0,
  add constraint guild_flags_are_known check (flags in (0, 1));

comment on column "character".guild.flags is 'The client''s guild flags: 1 when looted money is taxed for the bank, 0 when not.';
