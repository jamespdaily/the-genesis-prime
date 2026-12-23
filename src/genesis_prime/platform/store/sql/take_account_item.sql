-- A take of the entry `$4` of the inventory of the account `$2` by its character `$1`, all or
-- none, in one statement. Nothing is written unless the character is still held by the login
-- that takes (its `session_epoch` is `$3`), the account holds the entry, each stack to raise
-- is the character's, of its Item2, with the count it is held with, and, when the entitlement
-- id `$20` is not 0, the account's stored count of it with `$21` added is at most `$22`. That
-- count is then raised by `$21`, or stored at it when the account has none. The entry is deleted,
-- or kept when `$5` is true. When the currency id `$6` is not 0, the amount `$7` is added to the
-- account's total of it, which is made at that amount when the account has no row. Each stack of
-- the lists `$8` to `$11` at the same position (an item's guid, its Item2, the count it is held
-- with, the count it holds after) is raised, and a stack is inserted for each position of the
-- lists `$12` to `$19` (an Item2, a location, a bag index, a count, the item's random-stat word,
-- its charges, its flags byte and the Unix milliseconds it runs out, -1 for never). It returns
-- one row for each stack made, each with the account's total of the currency and its stored
-- count of the entitlement after the take (each empty when the take does not change it); one
-- row with no stack when none is made; and none when it changed nothing. A place that holds an
-- item breaks the table's `character_item_one_per_slot` at the statement's end and the
-- statement changes nothing.
--
-- It runs after lock_character_for_save.sql and lock_account_no_key.sql in one transaction,
-- so it reads the epoch and the entries that the statements it waited for left.
with grown as (
  select grow.item_guid, grow.item2_id, grow.held_count, grow.new_count
  from unnest($8::bigint[], $9::int[], $10::int[], $11::int[])
    as grow (item_guid, item2_id, held_count, new_count)
),
allowed as (
  select entry.account_item_row_id
  from character
  join account_item as entry on entry.account_id = character.account_id
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and entry.account_item_row_id = $4
    and (
      select count(*)
      from grown
      join character_item as held on held.item_guid = grown.item_guid
      where held.character_id = $1
        and held.item2_id = grown.item2_id
        and held.stack_count = grown.held_count
    ) = (select count(*) from grown)
    and (
      $20::int = 0
      or coalesce(
        (
          select stored.entitlement_count
          from account_entitlement as stored
          where stored.account_id = $2 and stored.entitlement_id = $20::int
        ),
        0
      ) + $21::int <= $22::int
    )
),
taken as (
  delete from account_item as entry
  using allowed
  where entry.account_item_row_id = allowed.account_item_row_id
    and not $5::boolean
  returning entry.account_item_row_id
),
granted as (
  insert into account_currency (account_id, account_currency_type_id, amount)
  select $2, $6::int, $7::bigint
  from allowed
  where $6::int <> 0
  on conflict (account_id, account_currency_type_id) do update
    set amount = account_currency.amount + excluded.amount
  returning amount
),
entitled as (
  insert into account_entitlement (account_id, entitlement_id, entitlement_count)
  select $2, $20::int, $21::int
  from allowed
  where $20::int <> 0
  on conflict (account_id, entitlement_id) do update
    set entitlement_count = account_entitlement.entitlement_count + excluded.entitlement_count
  returning entitlement_count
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
  select $1, new_stack.item2_id, new_stack.location::smallint, new_stack.bag_index, new_stack.stack_count, new_stack.random_stats, new_stack.charges, new_stack.item_flags::smallint, nullif(new_stack.expires_at_unix_ms, -1)
  from unnest($12::int[], $13::int[], $14::int[], $15::int[], $16::bigint[], $17::int[], $18::int[], $19::bigint[])
    with ordinality as new_stack (item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, position)
  where exists (select 1 from allowed)
  order by new_stack.position
  returning item_guid, item2_id, location::int as location, bag_index, stack_count, random_stats, charges, item_flags::int as item_flags, expires_at_unix_ms
)
select
  granted.amount as total,
  entitled.entitlement_count as entitlement_total,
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
left join granted on true
left join entitled on true
left join made on true
order by made.item_guid;
