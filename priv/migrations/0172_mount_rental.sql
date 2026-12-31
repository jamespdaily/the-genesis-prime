-- A rented mount (Spell4 77358, 77504, 80222) is a collected spell until its time is over: the
-- licence's row says how long (`Spell4Effects.durationTime`). The time stops while the player is
-- away, which is the server's choice: a load moves the end on by the time since the last save
-- (move_character_rentals.sql). A spell the character owns for good has no end.
alter table "character".character_collected_spell
  add column ends_at_unix_ms bigint,
  add column end_moved_at_unix_ms bigint
    constraint end_moved_only_of_a_rental
    check (end_moved_at_unix_ms is null or ends_at_unix_ms is not null);

comment on column "character".character_collected_spell.ends_at_unix_ms is
  'the Unix millisecond a rented mount''s time ends if the player stays; null for a spell owned for good';
comment on column "character".character_collected_spell.end_moved_at_unix_ms is
  'the Unix millisecond of the last load that moved the end, so a second load before the next save moves it by the time since that load alone; null before the first';
