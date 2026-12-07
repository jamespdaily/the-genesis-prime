-- The rest experience a character has stored, and when the character was last
-- saved, so the next entry can work out how long it was away.
--
-- rest_experience is the pool the client's experience bar shows (0x25E,
-- opcode.0x25e) and a kill spends part of (0x1ac). A character saved before this
-- column has none, so the default 0 needs no backfill. A saved pool is not
-- negative, and an integer holds at most 2^31 - 1, so the database refuses the
-- value the client's 0x25E breaks on (2^31 or more, opcode.0x25e.safe_body). The
-- cap the pool lies under is the client's XpPerLevel table's, which the migration
-- cannot read, so the rule holds that bound.
--
-- last_saved_at is the database clock at the last save (save_place.sql sets it),
-- so a worker's own clock never enters the away time: load_character.sql answers
-- the seconds from it to the load's own now(). A character that exists before this
-- column starts its away time at the migration, which is the least it was away.
alter table character
  add column rest_experience integer not null default 0,
  add column last_saved_at timestamptz not null default now(),
  add constraint character_rest_experience_is_not_negative
    check (rest_experience >= 0);
