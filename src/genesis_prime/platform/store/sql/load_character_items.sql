-- The items a character holds in its equipped slots, inventory and bank, and in its account's
-- realm bank while borrow_realm_bank_items.sql has it among them (location 10), in
-- the order world entry sends them: by location, then bag index. A row saved before the
-- charges column has no charges (null), which world entry fills. `item_flags` is the
-- item's flags byte as the client reads it and `expires_at_unix_ms` the moment it runs out
-- (NULL for an item that does not). `refund_until_unix_ms`, `refund_unit_price` and
-- `refund_currency_type_id` are the open refund of a stack bought from a vendor, all NULL for any other.
-- `durability_lost` is the points of durability the item has lost.
-- The columns after them are the item's crafted_item row, all NULL for an item no one crafted,
-- then its item_runes row, NULL for an item whose slots and runes were never changed.
select
  item.item_guid,
  item.item2_id,
  item.location::int as location,
  item.bag_index,
  item.stack_count,
  item.random_stats,
  item.charges,
  item.item_flags::int as item_flags,
  item.expires_at_unix_ms,
  item.refund_until_unix_ms,
  item.refund_unit_price,
  item.refund_currency_type_id,
  item.durability_lost::int as durability_lost,
  crafted.core_item2_id,
  crafted.property_ids,
  crafted.charges as socket_charges,
  crafted.charge_step,
  crafted.split,
  crafted.crafter_character_id,
  runes.slot_word as rune_slot_word,
  runes.rune_item_ids
from character_item as item
left join crafted_item as crafted on crafted.item_guid = item.item_guid
left join item_runes as runes on runes.item_guid = item.item_guid
where item.character_id = $1
order by item.location, item.bag_index;
