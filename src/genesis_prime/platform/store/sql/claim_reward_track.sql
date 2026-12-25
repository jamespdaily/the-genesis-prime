-- The claim of a reward track milestone by the character `$1` of the account `$2`, all or none,
-- in one statement. The character's row of the track `$4` is set to the claimed mask `$7`
-- (a row made with the points `$6` when it has none), only while the character is still held by
-- the login that claims (its `session_epoch` is `$3`), the track's `claimed_mask` is exactly `$5`
-- (a missing row reads as 0), the character holds exactly `$8` credits (a missing row reads as 0)
-- and each stack to raise is the character's, of its Item2, with the count it is held with. The
-- check of `claimed_mask` is made again against the row at the moment of the write, so of two
-- claims that run together the second changes nothing. The credits are set to `$9` only when
-- `$9` is not `$8` (a claim that pays none writes no credits row). Each stack of the lists `$10`
-- to `$13` at the same position (an item's guid, its Item2, the count it is held with, the count
-- it holds after) is raised, and a stack is inserted for each position of the lists `$14` to
-- `$21` (an Item2, a location, a bag index, a count, the item's random-stat word, its charges,
-- its flags byte and the Unix milliseconds it runs out, -1 for never). When the AccountItem id
-- `$22` is not 0, an entry of it is added to the account's inventory. It returns one row for
-- each stack made, each with the row the track now holds (its points and mask) and the credits
-- held after and the id of the entry added, when one is; one row with no stack when none is
-- made; and none when it changed nothing. A place
-- that holds an item breaks the table's `character_item_one_per_slot` at the statement's end and
-- the statement changes nothing. Whether a stack may hold its new count is the Item2's
-- maxStackCount, which the rule checks.
--
-- It runs after lock_character_for_save.sql in one transaction, so it waits for a login that
-- is raising the epoch and then reads the epoch that login stored.
with grown as (
  select grow.item_guid, grow.item2_id, grow.held_count, grow.new_count
  from unnest($10::bigint[], $11::int[], $12::int[], $13::int[])
    as grow (item_guid, item2_id, held_count, new_count)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.claimed_mask
      from character_reward_track as held
      where held.character_id = character.character_id
        and held.reward_track_id = $4
    ), 0) = $5
    and coalesce((
      select held.amount
      from character_currency as held
      where held.character_id = character.character_id
        and held.currency_type_id = 1
    ), 0) = $8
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
  insert into character_reward_track (character_id, reward_track_id, points, claimed_mask)
  select allowed.character_id, $4, $6, $7
  from allowed
  on conflict (character_id, reward_track_id) do update
    set claimed_mask = excluded.claimed_mask
    where character_reward_track.claimed_mask = $5
  returning points, claimed_mask
),
paid as (
  insert into character_currency (character_id, currency_type_id, amount)
  select $1, 1, $9
  from stored
  where $9 <> $8
  on conflict (character_id, currency_type_id) do update
    set amount = excluded.amount
  returning amount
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
kept as (
  insert into account_item (account_id, account_item_id)
  select $2, $22
  from stored
  where $22::int <> 0
  returning account_item_row_id
),
made as (
  insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms)
  select $1, new_stack.item2_id, new_stack.location::smallint, new_stack.bag_index, new_stack.stack_count, new_stack.random_stats, new_stack.charges, new_stack.item_flags::smallint, nullif(new_stack.expires_at_unix_ms, -1)
  from unnest($14::int[], $15::int[], $16::int[], $17::int[], $18::bigint[], $19::int[], $20::int[], $21::bigint[])
    with ordinality as new_stack (item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, position)
  where exists (select 1 from stored)
  order by new_stack.position
  returning item_guid, item2_id, location::int as location, bag_index, stack_count, random_stats, charges, item_flags::int as item_flags, expires_at_unix_ms
)
select
  stored.points,
  stored.claimed_mask,
  $9::bigint as credits,
  made.item_guid,
  made.item2_id,
  made.location,
  made.bag_index,
  made.stack_count,
  made.random_stats,
  made.charges,
  made.item_flags,
  made.expires_at_unix_ms,
  coalesce((select array_agg(kept.account_item_row_id) from kept), '{}') as entry_ids
from stored
left join made on true
order by made.item_guid;
