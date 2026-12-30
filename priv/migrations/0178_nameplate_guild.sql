alter table "character"."character" add column nameplate_guild_id bigint;
comment on column "character"."character".nameplate_guild_id is
  'The guild or circle the player picked for its nameplate. It may name one the character has left: the server then shows its guild, else its first circle.';
