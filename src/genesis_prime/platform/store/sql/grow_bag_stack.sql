-- Adds `$8` to a stack of the character `$1`: the item `$2` in the bag index `$3` holding
-- Item2 `$4`, `$5` of them, the random-stat word `$6` and the flags byte `$7` (bit 3 not
-- compared), with no moment it runs out. It returns no row, and changes nothing, when the stack
-- is not as named.
update character_item
set stack_count = stack_count + $8
where item_guid = $2
  and character_id = $1
  and location = 1
  and bag_index = $3
  and item2_id = $4
  and stack_count = $5
  and random_stats = $6
  and (item_flags | 8) = ($7::int | 8)
  and expires_at_unix_ms is null
returning item_guid;
