-- Moves the items of the list `$2` of the bank of the guild `$1` into the mail `$3`, each at its
-- position in the list counted from 0, under its guid and with its own random-stat word,
-- charges, flags and lost durability.
with left_bank as (
  delete from "character".guild_bank_item
  where guild_id = $1 and item_guid = any($2::bigint[])
  returning item_guid, item2_id, stack_count, random_stats, charges, item_flags, durability_lost
)
insert into mail_item (item_guid, mail_id, position, item2_id, stack_count, random_stats, charges,
  item_flags, durability_lost)
select item_guid, $3, (array_position($2::bigint[], item_guid) - 1)::smallint, item2_id,
  stack_count, random_stats, charges, item_flags, durability_lost
from left_bank
returning item_guid;
