-- Gives the character `$1` of the account `$2` the item of the PathReward row `$4`, once, in
-- one statement. The ledger row of the reward is stored, only while the character is still held
-- by the login that claims (its `session_epoch` is `$3`) and each stack to raise is the
-- character's, of its Item2, with the count it is held with; a ledger row the character holds
-- already is left as it is, and then no item is made. Each stack of the lists `$5` to `$8` at
-- the same position (an item's guid, its Item2, the count it is held with, the count it holds
-- after) is raised, and a stack is inserted for each position of the lists `$9` to `$16` (an
-- Item2, a location, a bag index, a count, the item's random-stat word, its charges, its flags
-- byte and the Unix milliseconds it runs out, -1 for never). It returns one row for each stack
-- made with `stored` true; one row with no stack when none is made, its `stored` false when the
-- ledger already held the reward; and none when the login is not the character's or a stack to
-- raise is not as held. A place that holds an item breaks the table's
-- `character_item_one_per_slot` at the statement's end and the statement changes nothing.
-- Whether a stack may hold its new count is the Item2's maxStackCount, which the rule checks.
--
-- It runs after lock_character_for_save.sql in one transaction, so it waits for a login that
-- is raising the epoch and then reads the epoch that login stored.
with grown as (
  select grow.item_guid, grow.item2_id, grow.held_count, grow.new_count
  from unnest($5::bigint[], $6::int[], $7::int[], $8::int[])
    as grow (item_guid, item2_id, held_count, new_count)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and (
      select count(*)
      from grown
      join character_item as held on held.item_guid = grown.item_guid
      where held.character_id = $1
        and held.item2_id = grown.item2_id
        and held.stack_count = grown.held_count
    ) = (select count(*) from grown)
),
stored as (
  insert into character_path_reward (character_id, path_reward_id)
  select allowed.character_id, $4
  from allowed
  on conflict (character_id, path_reward_id) do nothing
  returning path_reward_id
),
raised as (
  update character_item as held
  set stack_count = grown.new_count
  from grown
  where held.item_guid = grown.item_guid
    and held.character_id = $1
    and exists (select 1 from stored)
  returning held.item_guid
),
made as (
  insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms)
  select $1, new_stack.item2_id, new_stack.location::smallint, new_stack.bag_index, new_stack.stack_count, new_stack.random_stats, new_stack.charges, new_stack.item_flags::smallint, nullif(new_stack.expires_at_unix_ms, -1)
  from unnest($9::int[], $10::int[], $11::int[], $12::int[], $13::bigint[], $14::int[], $15::int[], $16::bigint[])
    with ordinality as new_stack (item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, position)
  where exists (select 1 from stored)
  order by new_stack.position
  returning item_guid, item2_id, location::int as location, bag_index, stack_count, random_stats, charges, item_flags::int as item_flags, expires_at_unix_ms
)
select
  exists (select 1 from stored) as stored,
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
