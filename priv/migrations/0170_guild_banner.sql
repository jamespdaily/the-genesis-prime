alter table "character".guild
  add column banner integer[] not null default array_fill(0, array[12]),
  add constraint guild_banner_is_whole check (
    cardinality(banner) = 12 and 0 <= all (banner) and 16383 >= all (banner));

comment on column "character".guild.banner is 'The guild''s banner: the background icon, the foreground icon and the scan lines, each a part and three colours. All 0 for a guild that has designed none.';

alter table "character".character
  add column holomark smallint not null default 0,
  add constraint character_holomark_bits check (holomark between 0 and 15);

comment on column "character".character.holomark is 'What the player chose for the guild holomark, a sum: 1 the left mark hidden, 2 the right, 4 the back, 8 the near distance.';
