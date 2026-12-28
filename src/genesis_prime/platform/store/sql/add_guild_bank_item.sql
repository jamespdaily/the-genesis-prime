-- A new stack in the slot `$3` of the tab `$2` of the bank of the guild `$1`: the part of
-- another stack, with Item2 `$4`, `$5` of them, the random-stat word `$6`, the charges `$7`, the
-- flags byte `$8` and `$9` points of durability lost. The database gives the new item its guid
-- (opcode.0x111.guid).
insert into "character".guild_bank_item (item_guid, guild_id, tab, slot, item2_id, stack_count,
  random_stats, charges, item_flags, durability_lost)
values (nextval(pg_get_serial_sequence('character_item', 'item_guid')), $1, $2::int::smallint,
  $3::int::smallint, $4, $5, $6, $7, $8::int::smallint, $9::int::smallint)
returning item_guid;
