-- Puts each item of the list `$2` of the bank of the guild `$1` in the tab and the slot at the
-- same position of the lists `$3` and `$4`. The slots are unique at the statement's end, so one
-- statement swaps two items; a slot that another item holds breaks
-- `guild_bank_item_one_in_a_slot` and the statement changes nothing.
update "character".guild_bank_item as held
set tab = placed.tab::smallint, slot = placed.slot::smallint
from unnest($2::bigint[], $3::int[], $4::int[]) as placed (item_guid, tab, slot)
where held.guild_id = $1 and held.item_guid = placed.item_guid
returning held.item_guid;
