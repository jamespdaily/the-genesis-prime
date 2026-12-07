-- The rest experience a character has stored, and when the character was last
-- saved, so the next entry can work out how long it was away.
--
-- rest_experience is the pool the client's experience bar shows (0x25E,
-- opcode.0x25e) and a kill spends part of (0x1ac). A character saved before this
-- column has none, so the default 0 needs no backfill. A saved pool is not
-- negative (the check below). An integer holds at most 2^31 - 1, and the client's
-- 0x25E breaks on 2^31 or more (opcode.0x25e.safe_body). The column never holds a
-- value of 2^31 or more: the store's driver sends the low 32 bits of a larger
-- number. A pool from 2^31 to 2^32 - 1 reaches the column negative and the check
-- below refuses it (`PlaceRefused`). One of 2^32 or more reaches it as its low 32
-- bits: stored as that number when they are below 2^31, refused as negative when
-- they are not (2^32 + 2^31 is refused; measured on a database of this migration). No pool
-- reaches either: the most a pool holds is the cap of the widest level span of the
-- client's XpPerLevel table, 3,747,120 (1.5 of level 49's 2,498,080), which the
-- rule holds, since the migration cannot read the table.
--
-- last_saved_at is the time of the last save, which create_character.sql and
-- save_place.sql set from the Unix milliseconds the creating or saving connection
-- gives (its recorded clock), and load_character.sql answers back to the
-- millisecond: the entry counts the time away on its own recorded clock, so a
-- replay of a recording counts the time it counted live. Neither a worker's clock
-- nor, after this migration, the database's enters it. A character that exists
-- before this column starts its time at the migration, the default, which is the
-- least it was away.
alter table character
  add column rest_experience integer not null default 0,
  add column last_saved_at timestamptz not null default now(),
  add constraint character_rest_experience_is_not_negative
    check (rest_experience >= 0);
