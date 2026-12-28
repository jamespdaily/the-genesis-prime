-- Moves the whole stack of the item `$3` of the bank of the guild `$2` into the bag index `$4`
-- of the character `$1`, under its guid. A slot that holds an item breaks
-- `character_item_one_per_slot` and the statement changes nothing.
with left_bank as (
  delete from "character".guild_bank_item
  where guild_id = $2 and item_guid = $3
  returning item_guid, item2_id, stack_count, random_stats, charges, item_flags, durability_lost
)
insert into character_item (item_guid, character_id, item2_id, location, bag_index, stack_count,
  random_stats, charges, item_flags, durability_lost)
overriding system value
select item_guid, $1, item2_id, 1, $4, stack_count, random_stats, charges, item_flags,
  durability_lost
from left_bank
returning item_guid;
