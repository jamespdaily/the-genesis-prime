-- The daily login rewards of the account `$2` claimed by its character `$1`, all or none, in
-- one statement. The account's row is set to the login days `$5`, streak `$6`, last login day
-- `$7` and claimed-through day `$8`, only while the character is still held by the login that
-- claims (its `session_epoch` is `$3`), the account's `claimed_through` is exactly `$4` (a
-- missing row reads as 0) and each stack to raise is the character's, of its Item2, with the
-- count it is held with. The check of `claimed_through` is made again against the row at the
-- moment of the write, so of two claims that run together the second changes nothing. Each stack
-- of the lists `$9` to `$12` at the same position (an item's guid, its Item2, the count it is
-- held with, the count it holds after) is raised, a stack is inserted for each position of the
-- lists `$13` to `$20` (an Item2, a location, a bag index, a count, the item's random-stat word,
-- its charges, its flags byte and the Unix milliseconds it runs out, -1 for never), and each
-- login day of the list `$21` adds an entry to the account inventory of the account item at the
-- same position of the list `$22`, the earliest day first. It returns one row for each stack
-- made, each with the row stored and the ids and account items of the entries added; one row
-- with no stack when none is made; and none when it changed nothing. A place that holds an item breaks the table's
-- `character_item_one_per_slot` at the statement's end and the statement changes nothing.
--
-- It runs after lock_character_for_save.sql in one transaction, so it waits for a login that
-- is raising the epoch and then reads the epoch that login stored.
with grown as (
  select grow.item_guid, grow.item2_id, grow.held_count, grow.new_count
  from unnest($9::bigint[], $10::int[], $11::int[], $12::int[])
    as grow (item_guid, item2_id, held_count, new_count)
),
allowed as (
  select character.account_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.claimed_through
      from account_daily_login as held
      where held.account_id = character.account_id
    ), 0) = $4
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
  insert into account_daily_login (account_id, login_days, streak, last_login_day, claimed_through)
  select allowed.account_id, $5, $6, $7, $8
  from allowed
  on conflict (account_id) do update
    set login_days = greatest(account_daily_login.login_days, excluded.login_days),
        streak = case
          when excluded.last_login_day >= account_daily_login.last_login_day then excluded.streak
          else account_daily_login.streak
        end,
        last_login_day = greatest(account_daily_login.last_login_day, excluded.last_login_day),
        claimed_through = excluded.claimed_through
    where account_daily_login.claimed_through = $4
  returning login_days, streak, last_login_day, claimed_through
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
  select $2, day.account_item_id
  from unnest($21::int[], $22::int[]) as day (login_day, account_item_id)
  where exists (select 1 from stored)
  order by day.login_day
  returning account_item_row_id, account_item_id
),
made as (
  insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms)
  select $1, new_stack.item2_id, new_stack.location::smallint, new_stack.bag_index, new_stack.stack_count, new_stack.random_stats, new_stack.charges, new_stack.item_flags::smallint, nullif(new_stack.expires_at_unix_ms, -1)
  from unnest($13::int[], $14::int[], $15::int[], $16::int[], $17::bigint[], $18::int[], $19::int[], $20::bigint[])
    with ordinality as new_stack (item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, position)
  where exists (select 1 from stored)
  order by new_stack.position
  returning item_guid, item2_id, location::int as location, bag_index, stack_count, random_stats, charges, item_flags::int as item_flags, expires_at_unix_ms
)
select
  stored.login_days,
  stored.streak,
  stored.last_login_day,
  stored.claimed_through,
  made.item_guid,
  made.item2_id,
  made.location,
  made.bag_index,
  made.stack_count,
  made.random_stats,
  made.charges,
  made.item_flags,
  made.expires_at_unix_ms,
  coalesce((select array_agg(kept.account_item_row_id order by kept.account_item_row_id) from kept), '{}') as entry_ids,
  coalesce((select array_agg(kept.account_item_id order by kept.account_item_row_id) from kept), '{}') as entry_account_item_ids
from stored
left join made on true
order by made.item_guid;
