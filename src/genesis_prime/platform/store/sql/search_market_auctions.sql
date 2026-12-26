-- The ids of one page of the auctions with time left and a seller that match, each with how
-- many match in all. `$1`, `$2` and `$3` are the Item2 family, category and type, 0 for any, and `$4` the
-- Item2 ids, empty for any. `$5` with `$6` are UnitProperty2 ids with the least value each,
-- `$7` with `$8` with the most; a property the item does not give is 0. `$9` to `$10` are the
-- item levels and `$11` to `$12` the qualities. `$13` with `$14` are rune slot types with the
-- least count of each. `$15` is the most buyout, 0 for none, which leaves out an auction with
-- no buyout. `$16`, `$17`, `$18`, `$19` and `$20` are the race, class, faction, level and
-- class proficiencies of who must be able to use the item, 0 for one not asked. `$21` is the
-- order (0 minimum bid, 1 buyout, 2 time left, 3 the value of the property `$23`), reversed
-- when `$22`. Guesses of the server's: the minimum bid's order is by the larger of the minimum
-- and the current bid, an auction with no buyout is last in both directions of the buyout's
-- order, a property the item does not give orders as 0, and equal ones go by id. `$24` is the
-- page's size and `$25` how many it skips.
select
  auction.auction_id,
  count(*) over ()::int as total
from market_auction as auction
where auction.ends_at > now()
  and auction.seller_id is not null
  and ($1::int = 0 or auction.family = $1)
  and ($2::int = 0 or auction.category = $2)
  and ($3::int = 0 or auction.item_type = $3)
  and (cardinality($4::int[]) = 0 or auction.item2_id = any($4::int[]))
  and not exists (
    select 1
    from unnest($5::int[], $6::real[]) as asked (property_id, bound)
    where coalesce(auction.property_values[array_position(auction.property_ids, asked.property_id)], 0)
      < asked.bound
  )
  and not exists (
    select 1
    from unnest($7::int[], $8::real[]) as asked (property_id, bound)
    where coalesce(auction.property_values[array_position(auction.property_ids, asked.property_id)], 0)
      > asked.bound
  )
  and auction.item_level between $9::int and $10::int
  and auction.quality between $11::int and $12::int
  and not exists (
    select 1
    from unnest($13::int[], $14::bigint[]) as asked (rune_type, least)
    where (
      select count(*)
      from unnest(auction.rune_types) as slot (rune_type)
      where slot.rune_type = asked.rune_type
    ) < asked.least
  )
  and ($15::bigint = 0 or auction.buyout between 1 and $15)
  and ($16::int = 0 or auction.race_mask = 0 or auction.race_mask & (1 << ($16 - 1)) <> 0)
  and ($17::int = 0 or auction.class_mask = 0 or auction.class_mask & (1 << ($17 - 1)) <> 0)
  and ($18::int = 0 or auction.faction_id = 0 or auction.faction_id = $18)
  and ($19::bigint = 0 or auction.required_level <= $19)
  and ($20::int = 0 or auction.proficiency_mask = 0 or auction.proficiency_mask & $20 <> 0)
order by
  case when $21::int = 1 then auction.buyout = 0 end,
  case when $21 = 0 and not $22::bool then greatest(auction.min_bid, auction.current_bid) end,
  case when $21 = 0 and $22 then greatest(auction.min_bid, auction.current_bid) end desc,
  case when $21 = 1 and not $22 then auction.buyout end,
  case when $21 = 1 and $22 then auction.buyout end desc,
  case when $21 = 2 and not $22 then auction.ends_at end,
  case when $21 = 2 and $22 then auction.ends_at end desc,
  case when $21 = 3 and not $22 then
    coalesce(auction.property_values[array_position(auction.property_ids, $23::int)], 0) end,
  case when $21 = 3 and $22 then
    coalesce(auction.property_values[array_position(auction.property_ids, $23)], 0) end desc,
  auction.auction_id
limit $24 offset $25;
