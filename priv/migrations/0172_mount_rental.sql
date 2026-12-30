-- A rented mount (Spell4 77358, 77504, 80222) is a collected spell until its time is over: the
-- licence's row says how long (`Spell4Effects.durationTime`). The time runs while the player is
-- away, which is the server's choice. A spell the character owns for good has no end.
alter table "character".character_collected_spell
  add column ends_at_unix_ms bigint;

comment on column "character".character_collected_spell.ends_at_unix_ms is
  'the Unix millisecond a rented mount''s time ends; null for a spell owned for good';
