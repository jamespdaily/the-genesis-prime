-- A new stack of the character `$1` in the bag index `$2`: the part of a stack of a guild's
-- bank, with Item2 `$3`, `$4` of them, the random-stat word `$5`, the charges `$6`, the flags
-- byte `$7` and `$8` points of durability lost. The database gives it its guid. A slot that
-- holds an item breaks `character_item_one_per_slot` and the statement changes nothing.
insert into character_item (character_id, item2_id, location, bag_index, stack_count,
  random_stats, charges, item_flags, durability_lost)
values ($1, $3, 1, $2, $4, $5, $6, $7::int::smallint, $8::int::smallint)
returning item_guid;
