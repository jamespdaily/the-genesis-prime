-- A loot bag opened for the character `$1` of the account `$2`, all or none, in one statement:
-- the bag's stack (the item `$4`, at the place `$5` and `$6`, held with the count `$7`) is
-- deleted when `$8` is 0 and else set to the count `$8`; each stack of the lists `$10` to `$12`
-- at the same position (an item's guid, the count it is held with, the count it holds after) is
-- raised, and a stack of the Item2 `$9` is inserted at each place of the lists `$13` to `$19` (a
-- location, a bag index, a count, the item's random-stat word, its charges, its flags byte and
-- the Unix milliseconds it runs out, -1 for never). It changes only while the character is
-- still held by the login that asks, that is while its `session_epoch` ($3) is still the one
-- that login was told (load_character.sql), only while the bag's row and each stack to raise
-- are the character's and as the request holds them (a stack to raise is of the Item2 `$9`);
-- otherwise it changes nothing and returns no row.
--
-- The rows it returns are one for each stack made, each with the item's word, charges, flags
-- byte and the moment it runs out; one row with no stack when none is made. A place that holds
-- an item after the statement's changes (the bag's own place is free when the bag is deleted)
-- breaks the table's `character_item_one_per_slot` at the statement's end and the statement
-- changes nothing. Whether a stack may hold its new count is the Item2's maxStackCount, which
-- the rule checks. The statement runs after lock_character_for_save.sql in one transaction, so
-- it waits for a login that is raising the epoch and then reads the epoch that login stored.
with grown as (
  select grow.item_guid, grow.held_count, grow.new_count
  from unnest($10::bigint[], $11::int[], $12::int[])
    as grow (item_guid, held_count, new_count)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and $8 >= 0
    and exists (
      select 1
      from character_item as bag
      where bag.item_guid = $4
        and bag.character_id = $1
        and bag.location = $5
        and bag.bag_index = $6
        and bag.stack_count = $7
    )
    and (
      select count(*)
      from grown
      join character_item as held on held.item_guid = grown.item_guid
      where held.character_id = $1
        and held.item2_id = $9
        and held.stack_count = grown.held_count
    ) = (select count(*) from grown)
),
removed as (
  delete from character_item as bag
  where bag.item_guid = $4
    and bag.character_id = $1
    and $8 = 0
    and exists (select 1 from allowed)
  returning bag.item_guid
),
lowered as (
  update character_item as bag
  set stack_count = $8
  where bag.item_guid = $4
    and bag.character_id = $1
    and $8 > 0
    and exists (select 1 from allowed)
  returning bag.item_guid
),
raised as (
  update character_item as held
  set stack_count = grown.new_count
  from grown
  where held.item_guid = grown.item_guid
    and held.character_id = $1
    and exists (select 1 from allowed)
  returning held.item_guid
),
made as (
  insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms)
  select $1, $9, new_stack.location::smallint, new_stack.bag_index, new_stack.stack_count, new_stack.random_stats, new_stack.charges, new_stack.item_flags::smallint, nullif(new_stack.expires_at_unix_ms, -1)
  from unnest($13::int[], $14::int[], $15::int[], $16::bigint[], $17::int[], $18::int[], $19::bigint[])
    as new_stack (location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms)
  where exists (select 1 from allowed)
  returning item_guid, item2_id, location::int as location, bag_index, stack_count, random_stats, charges, item_flags::int as item_flags, expires_at_unix_ms
)
select
  allowed.character_id,
  made.item_guid,
  made.item2_id,
  made.location,
  made.bag_index,
  made.stack_count,
  made.random_stats,
  made.charges,
  made.item_flags,
  made.expires_at_unix_ms
from allowed
left join made on true
order by made.item_guid;
