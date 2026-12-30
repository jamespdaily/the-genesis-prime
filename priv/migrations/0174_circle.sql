-- Circles, the client's guild type 2, live in the guild's tables. A character is in one guild
-- at most and in circles beside it, so a membership is keyed by character and guild.
alter table "character".guild
  drop constraint guild_type_is_guild,
  add constraint guild_type_is_known check (guild_type in (1, 2));
comment on column "character".guild.guild_type is
  'The client''s guild type: 1, a guild; 2, a circle.';

alter table "character".guild_member
  drop constraint guild_member_type_is_guild,
  add constraint guild_member_type_is_known check (guild_type in (1, 2)),
  drop constraint guild_member_pkey,
  add constraint guild_member_pkey primary key (character_id, guild_id);

create unique index guild_member_one_guild
  on "character".guild_member (character_id) where guild_type = 1;
