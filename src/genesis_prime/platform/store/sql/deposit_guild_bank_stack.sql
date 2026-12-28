-- Moves a whole stack of the character `$1` into the slot `$10` of the tab `$9` of the bank of
-- the guild `$8`, under its guid, in one statement. The stack is the item `$2` in the bag index
-- `$3` holding Item2 `$4`, `$5` of them, the random-stat word `$6` and the flags byte `$7`, with
-- no moment it runs out; bit 3 of the flags is not compared (see move_items_to_mail.sql) and is
-- set in the bank's row, since a refund is not kept. It returns no row, and changes nothing,
-- when the stack is not as named.
--
-- The statement runs under the guild's row lock and the character's, which every write of its
-- items takes.
with left_bags as (
  delete from character_item as held
  where held.item_guid = $2
    and held.character_id = $1
    and held.location = 1
    and held.bag_index = $3
    and held.item2_id = $4
    and held.stack_count = $5
    and held.random_stats = $6
    and (held.item_flags | 8) = ($7::int | 8)
    and held.expires_at_unix_ms is null
  returning held.item_guid, held.item2_id, held.stack_count, held.random_stats, held.charges,
    held.item_flags, held.durability_lost
)
insert into "character".guild_bank_item (item_guid, guild_id, tab, slot, item2_id, stack_count,
  random_stats, charges, item_flags, durability_lost)
select item_guid, $8, $9::int::smallint, $10::int::smallint, item2_id, stack_count, random_stats,
  charges, item_flags | 8, durability_lost
from left_bags
returning item_guid;
