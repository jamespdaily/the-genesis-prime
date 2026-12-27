-- A sale to a vendor, all or none, in one statement: the amount the character `$1` of the
-- account `$2` holds of the currency type `$4` is set to `$6` (its row is made when the
-- character holds none), each stack of the lists `$7` to `$10` at the same position (an
-- item's guid, the location it is held at, the count it is held with, the count sold) that
-- is sold whole (the count sold is the count held) is deleted, and each that is sold in
-- part is lowered by the count sold. It changes only while the character is still held by
-- the login that asks, that is while its `session_epoch` ($3) is still the one that login
-- was told (load_character.sql), only while the character holds exactly `$5` of that
-- currency (the total the login holds, a missing row being 0) and not more than `$6`, and
-- only when every stack named is the character's, at the location named, with the count it
-- is held with; a stack that is missing, that another login moved or that holds another
-- count stops the whole sale, and it changes nothing and returns no row. The account's id
-- is in the statement, as for a load. The rows it returns are one for each stack sold,
-- each with the amount after the sale and the stack's random-stat word, charges, flags byte, moment it runs
-- out, lost durability and refund as the database held them (-1 for an item that does not run out, which the union's
-- column would otherwise type as never NULL), which the buyback entry keeps (a sale names at least one stack).
-- The columns after them are the stack's crafted_item row, all NULL for an item no one crafted;
-- the row itself stays, for the buy back that names the item's id again. So with its item_runes
-- row, in the last two columns.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with sold as (
  select sale.item_guid, sale.location, sale.held_count, sale.sold_count
  from unnest($7::bigint[], $8::int[], $9::int[], $10::int[])
    as sale (item_guid, location, held_count, sold_count)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.amount
      from character_currency as held
      where held.character_id = character.character_id
        and held.currency_type_id = $4
    ), 0) = $5
    and $6 >= $5
    and (
      select count(*)
      from sold
      join character_item as held on held.item_guid = sold.item_guid
      where held.character_id = $1
        and held.location = sold.location
        and held.stack_count = sold.held_count
        and sold.sold_count >= 1
        and sold.sold_count <= sold.held_count
    ) = (select count(*) from sold)
),
paid as (
  insert into character_currency (character_id, currency_type_id, amount)
  select allowed.character_id, $4, $6
  from allowed
  on conflict (character_id, currency_type_id) do update
    set amount = excluded.amount
  returning amount
),
removed as (
  delete from character_item as held
  using sold
  where held.item_guid = sold.item_guid
    and held.character_id = $1
    and sold.sold_count = sold.held_count
    and exists (select 1 from allowed)
  returning held.item_guid, held.random_stats, held.charges, held.item_flags, held.expires_at_unix_ms, held.refund_until_unix_ms, held.refund_unit_price, held.refund_currency_type_id, held.durability_lost
),
lowered as (
  update character_item as held
  set stack_count = sold.held_count - sold.sold_count
  from sold
  where held.item_guid = sold.item_guid
    and held.character_id = $1
    and sold.sold_count < sold.held_count
    and exists (select 1 from allowed)
  returning held.item_guid, held.random_stats, held.charges, held.item_flags, held.expires_at_unix_ms, held.refund_until_unix_ms, held.refund_unit_price, held.refund_currency_type_id, held.durability_lost
)
select
  paid.amount as amount,
  gone.item_guid,
  gone.random_stats,
  gone.charges,
  gone.item_flags::int as item_flags,
  coalesce(gone.expires_at_unix_ms, -1) as expires_at_unix_ms,
  coalesce(gone.refund_until_unix_ms, -1) as refund_until_unix_ms,
  coalesce(gone.refund_unit_price, -1) as refund_unit_price,
  coalesce(gone.refund_currency_type_id, -1) as refund_currency_type_id,
  gone.durability_lost::int as durability_lost,
  crafted.core_item2_id,
  crafted.property_ids,
  crafted.charges as socket_charges,
  crafted.charge_step,
  crafted.split,
  crafted.crafter_character_id,
  runes.slot_word as rune_slot_word,
  runes.rune_item_ids
from paid
join (
  select item_guid, random_stats, charges, item_flags, expires_at_unix_ms, refund_until_unix_ms, refund_unit_price, refund_currency_type_id, durability_lost from removed
  union all
  select item_guid, random_stats, charges, item_flags, expires_at_unix_ms, refund_until_unix_ms, refund_unit_price, refund_currency_type_id, durability_lost from lowered
) as gone on true
left join crafted_item as crafted on crafted.item_guid = gone.item_guid
left join item_runes as runes on runes.item_guid = gone.item_guid
order by gone.item_guid;
