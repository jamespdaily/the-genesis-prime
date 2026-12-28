-- Takes `$8` off a stack of the character `$1`: the item `$2` in the bag index `$3` holding
-- Item2 `$4`, `$5` of them, the random-stat word `$6` and the flags byte `$7` (bit 3 not
-- compared), with no moment it runs out. The row goes when `$8` is all of it. It returns no
-- row, and changes nothing, when the stack is not as named or holds fewer than `$8`.
with named as (
  select held.item_guid
  from character_item as held
  where held.item_guid = $2
    and held.character_id = $1
    and held.location = 1
    and held.bag_index = $3
    and held.item2_id = $4
    and held.stack_count = $5
    and held.random_stats = $6
    and (held.item_flags | 8) = ($7::int | 8)
    and held.expires_at_unix_ms is null
),
removed as (
  delete from character_item as held
  using named
  where held.item_guid = named.item_guid and held.stack_count = $8
  returning held.item_guid
),
lowered as (
  update character_item as held
  set stack_count = held.stack_count - $8
  from named
  where held.item_guid = named.item_guid and held.stack_count > $8
  returning held.item_guid
)
select item_guid from removed
union all
select item_guid from lowered;
