-- The auctions of the list `$1`, in its order, then those the character `$2` sells or leads
-- and are not in the list, in ascending id: each with the names of its seller and leader, the
-- milliseconds left (0 or less for one that ran out), its item and the item's crafted_item
-- row, all NULL for an item no one crafted, then its item_runes row, NULL for an item whose
-- runes and slots never changed. An id with no row is left out. It changes nothing.
select
  auction.auction_id,
  auction.seller_id,
  seller.name as seller_name,
  auction.top_bidder_id,
  bidder.name as bidder_name,
  auction.min_bid,
  auction.buyout,
  auction.current_bid,
  ceil(extract(epoch from auction.ends_at - now()) * 1000)::bigint as ends_in_ms,
  auction.item_guid,
  auction.item2_id,
  auction.stack_count,
  auction.random_stats,
  auction.charges,
  auction.item_flags,
  auction.durability_lost::int as durability_lost,
  crafted.core_item2_id,
  crafted.property_ids,
  crafted.charges as socket_charges,
  crafted.charge_step,
  crafted.split,
  crafted.crafter_character_id,
  runes.slot_word as rune_slot_word,
  runes.rune_item_ids
from market_auction as auction
left join character as seller on seller.character_id = auction.seller_id
left join character as bidder on bidder.character_id = auction.top_bidder_id
left join crafted_item as crafted on crafted.item_guid = auction.item_guid
left join item_runes as runes on runes.item_guid = auction.item_guid
where auction.auction_id = any($1::bigint[])
  or auction.seller_id = $2
  or auction.top_bidder_id = $2
order by array_position($1::bigint[], auction.auction_id), auction.auction_id;
