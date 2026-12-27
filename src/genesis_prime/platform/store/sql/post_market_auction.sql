-- Lists a stack of the character `$1` of the account `$2` for auction, all or none, in one
-- statement: the stack leaves the character's rows, the purse of the currency type `$4` goes
-- from `$5` to `$6`, and the auction is made from the stack that left, under its guid. The
-- stack is the item `$7` in the bag index `$8` holding Item2 `$9`, `$10` of them, the
-- random-stat word `$11`, the flags byte `$12` and `$29` points of durability lost, with no
-- moment it runs out; bit 3 of the flags is not compared (see move_items_to_mail.sql). `$13` is
-- the minimum bid, `$14` the buyout and `$15` how many seconds the auction lasts. `$16` to `$28`
-- are what a search reads of the item. It changes only while the login of the session epoch `$3`
-- holds the character, which holds exactly `$5` of the currency (a missing row being 0);
-- otherwise it changes nothing and returns no row.
--
-- The statement runs after lock_character_for_save.sql in one transaction.
with paid as (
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
),
left_bags as (
  delete from character_item as held
  where held.item_guid = $7
    and held.character_id = $1
    and held.location = 1
    and held.bag_index = $8
    and held.item2_id = $9
    and held.stack_count = $10
    and held.random_stats = $11
    and (held.item_flags | 8) = ($12::int | 8)
    and held.durability_lost = $29
    and held.expires_at_unix_ms is null
    and exists (select 1 from paid)
  returning held.item_guid, held.item2_id, held.stack_count, held.random_stats, held.charges,
    held.item_flags, held.durability_lost
),
purse as (
  insert into character_currency (character_id, currency_type_id, amount)
  select $1, $4, $6
  from left_bags
  on conflict (character_id, currency_type_id) do update
    set amount = excluded.amount
  returning amount
)
insert into market_auction (seller_id, min_bid, buyout, ends_at, item_guid, item2_id, stack_count,
  random_stats, charges, item_flags, durability_lost, family, category, item_type, quality, item_level, race_mask,
  class_mask, faction_id, required_level, proficiency_mask, rune_types, property_ids,
  property_values)
select $1, $13, $14, now() + $15::bigint * interval '1 second', item_guid, item2_id, stack_count,
  random_stats, charges, item_flags, durability_lost, $16, $17, $18, $19, $20, $21, $22, $23, $24, $25,
  $26::smallint[], $27::int[], $28::real[]
from left_bags
returning auction_id;
