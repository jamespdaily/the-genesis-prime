-- The experience a character has on each of the four paths, the four 32-bit words the
-- client's 0x6BC path message carries (opcode.0x6bc): Soldier, Settler, Scientist and
-- Explorer, one column each. The client derives each path's level from its experience,
-- so only the experience is stored. A character saved before these columns has none, so
-- the default 0 needs no backfill.
--
-- Each column is a bigint with a named check that the value is from 0 to 2^31 - 1, the
-- most a 32-bit word holds when it is read as signed. The client's reader keeps the four
-- words (opcode.0x6bc) and the bound is the safe side of either reading. An integer column
-- would not refuse a larger number: the store's driver sends the low 32 bits of an integer,
-- so 2^31 arrives negative and 2^32 + 5 arrives as 5 and is stored as that (measured on an
-- integer column). A bigint holds a number from -2^63 to 2^63 - 1 as sent, so the check
-- refuses every such value outside the range (`PlaceRefused`), as the achievement columns'
-- checks do. The driver still wraps a number past those limits (2^64 + 5 arrives as 5), so
-- the rule that adds experience caps the total itself.
-- The checks are ones of the character's own row: save_place.sql writes the four values
-- with the place under its fence, and load_character.sql answers them back.
alter table character
  add column soldier_experience bigint not null default 0,
  add column settler_experience bigint not null default 0,
  add column scientist_experience bigint not null default 0,
  add column explorer_experience bigint not null default 0,
  add constraint character_soldier_experience_is_in_range
    check (soldier_experience between 0 and 2147483647),
  add constraint character_settler_experience_is_in_range
    check (settler_experience between 0 and 2147483647),
  add constraint character_scientist_experience_is_in_range
    check (scientist_experience between 0 and 2147483647),
  add constraint character_explorer_experience_is_in_range
    check (explorer_experience between 0 and 2147483647);
