-- The runes of a weapon or armor that has had one put into it: one row for each such item.
-- The item's guid is its key, and the guid stays the item's through every move, sale and buy
-- back, so the row is read wherever the item is and no move writes it. No foreign key names
-- the item: the item leaves character_item while it is in a buyback list.
--
-- `slot_word` is the rune slot word the client is sent, which names the type of each slot,
-- kept as it was when the runes were put in. `rune_item_ids` holds the Item2 of the rune in
-- each slot, in slot order, 0 for an empty one.
create table "character".item_runes (
  item_guid bigint not null,
  slot_word integer not null,
  rune_item_ids integer[] not null,
  constraint item_runes_pkey primary key (item_guid),
  constraint item_runes_slot_word_is_not_negative check (slot_word >= 0),
  constraint item_runes_holds_one_to_eight_ids check (
    cardinality(rune_item_ids) between 1 and 8
    and array_position(rune_item_ids, null) is null
    and 0 <= all (rune_item_ids)
    and 262143 >= all (rune_item_ids))
);
comment on table "character".item_runes is 'The rune slots of an item that has had a rune put into it, one row for each.';
comment on column "character".item_runes.item_guid is 'The item''s guid, the same wherever the item is.';
comment on column "character".item_runes.slot_word is 'The rune slot word as the client is sent it: the type of each slot.';
comment on column "character".item_runes.rune_item_ids is 'The Item2 of the rune in each slot, in slot order, 0 for none.';
