-- The items in the tabs `$2` of the bank of the guild `$1`, those in the slots `$3` alone when it
-- names any, by tab and then by slot. The columns after the item's own are its crafted_item row,
-- all NULL for an item no one crafted, then its item_runes row, NULL for an item no rune was put
-- into.
select
  item.item_guid,
  item.tab::int as tab,
  item.slot::int as slot,
  item.item2_id,
  item.stack_count,
  item.random_stats,
  item.charges,
  item.item_flags::int as item_flags,
  item.durability_lost::int as durability_lost,
  crafted.core_item2_id,
  crafted.property_ids,
  crafted.charges as socket_charges,
  crafted.charge_step,
  crafted.split,
  crafted.crafter_character_id,
  runes.slot_word as rune_slot_word,
  runes.rune_item_ids
from "character".guild_bank_item as item
left join crafted_item as crafted on crafted.item_guid = item.item_guid
left join item_runes as runes on runes.item_guid = item.item_guid
where item.guild_id = $1 and item.tab = any($2::int[])
  and (cardinality($3::int[]) = 0 or item.slot = any($3::int[]))
order by item.tab, item.slot;
