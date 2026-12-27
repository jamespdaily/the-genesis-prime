-- A crafted item names its maker only when a talent of the maker says so, so its row holds 0
-- for none.
alter table "character".crafted_item
  drop constraint crafted_item_maker_is_a_character,
  add constraint crafted_item_maker_is_a_character check (crafter_character_id >= 0);
comment on column "character".crafted_item.crafter_character_id is 'The character that made the item, which may since be deleted, 0 for an item that names no maker.';
