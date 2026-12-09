-- The paths a character has unlocked, the 4 bits the client's 0x6BC path message carries
-- (opcode.0x6bc): path n is bit n (Soldier 0, Settler 1, Scientist 2, Explorer 3). The
-- character's own path is always unlocked, so a character made before this column holds the
-- bit of its own path alone, as a character created after it does (create_character.sql).
--
-- The column has no default: a default would have to hold the active path's bit for every
-- path, and none does but 15, which would unlock every path. Each insert into the table
-- names the mask (`1 << path` for a new character), and the backfill below gives the rows
-- that exist the same value before the column is made not null.
--
-- Two named checks, both ones of the character's own row, answered back as `SaveRefused`
-- when the unlock's statement (unlock_path.sql) would break them: the mask is from 0 to 15
-- (4 bits), and it holds the bit of the character's active path.
alter table character add column unlocked_paths int;

update character set unlocked_paths = 1 << path::int;

alter table character
  alter column unlocked_paths set not null,
  add constraint character_unlocked_paths_is_in_range
    check (unlocked_paths between 0 and 15),
  add constraint character_unlocked_paths_has_the_active_path
    check ((unlocked_paths & (1 << path::int)) <> 0);
