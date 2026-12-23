-- The swap of a trade, all or none, in one statement. The two sides are the lists $1 to $6 at the
-- same position: the character, its account, the epoch its login was told (load_character.sql),
-- the credits it holds, the credits it gives and the most it may hold after when it gets any.
-- The stacks are the lists $8 to $16 at the same position: the guid, the character that gives it,
-- the character that gets it, the inventory slot it is held at, the slot it goes to, its Item2,
-- its count, its flags byte and its random-stat word. $7 is the currency type of credits.
--
-- It changes only when both characters are still held by the logins that ask, each holds exactly
-- the credits named (a missing row being 0) and at least what it gives, no side that gets credits
-- passes its most, and every stack is in the giver's inventory (location 1) as named; otherwise
-- it changes nothing. Bit 3 of the flags is not compared: a login sets it in memory alone when
-- the refund of a stack ends. What a side holds after is worked out here from the two amounts
-- given, so the sum of the two purses cannot change. A stack keeps its guid and loses its refund.
--
-- The stacks change owner and slot in one update under the deferrable unique key
-- `character_item_one_per_slot`, which is checked at the statement's end, so a slot a stack leaves
-- may take one that comes.
--
-- The one row it returns counts the stacks moved and the purses written: every stack named and 2,
-- or 0 and 0. The transaction rolls back for any other count.
--
-- The statement runs after lock_character_for_save.sql for both characters, the lower character
-- id first, in one transaction, so it waits for a login that is raising an epoch and then reads
-- the epoch that login stored, and two swaps between the same two never wait in a circle.
with side as (
  select *
  from unnest($1::bigint[], $2::bigint[], $3::bigint[], $4::bigint[], $5::bigint[], $6::bigint[])
    as side (character_id, account_id, session_epoch, held, given, most)
),
stack as (
  select *
  from unnest(
    $8::bigint[], $9::bigint[], $10::bigint[], $11::int[], $12::int[], $13::int[], $14::int[],
    $15::int[], $16::bigint[]
  ) as stack (
    item_guid, giver_id, taker_id, from_index, to_index, item2_id, stack_count, item_flags,
    random_stats
  )
),
purse as (
  select side.character_id, side.held - side.given + other.given as after
  from side
  join side as other on other.character_id <> side.character_id
  join character
    on character.character_id = side.character_id
    and character.account_id = side.account_id
    and character.session_epoch = side.session_epoch
  where coalesce((
      select currency.amount
      from character_currency as currency
      where currency.character_id = side.character_id
        and currency.currency_type_id = $7
    ), 0) = side.held
    and side.given >= 0
    and side.given <= side.held
    and (other.given = 0 or side.held - side.given + other.given <= side.most)
),
matched as (
  select held.item_guid, stack.taker_id, stack.to_index
  from stack
  join character_item as held on held.item_guid = stack.item_guid
  join side as giver on giver.character_id = stack.giver_id
  join side as taker on taker.character_id = stack.taker_id
  where held.character_id = stack.giver_id
    and stack.taker_id <> stack.giver_id
    and held.location = 1
    and held.bag_index = stack.from_index
    and held.item2_id = stack.item2_id
    and held.stack_count = stack.stack_count
    and (held.item_flags | 8) = (stack.item_flags | 8)
    and held.random_stats = stack.random_stats
),
allowed as (
  select 1 as one
  where (select count(*) from purse) = 2
    and (select count(distinct item_guid) from matched) = (select count(*) from stack)
),
moved as (
  update character_item as held
  set character_id = matched.taker_id,
    bag_index = matched.to_index,
    refund_until_unix_ms = null,
    refund_unit_price = null,
    refund_currency_type_id = null
  from matched
  where held.item_guid = matched.item_guid
    and exists (select 1 from allowed)
  returning held.item_guid
),
paid as (
  insert into character_currency (character_id, currency_type_id, amount)
  select purse.character_id, $7, purse.after
  from purse
  where exists (select 1 from allowed)
  on conflict (character_id, currency_type_id) do update
    set amount = excluded.amount
  returning character_id
)
select
  (select count(*) from moved)::int as moved,
  (select count(*) from paid)::int as paid;
