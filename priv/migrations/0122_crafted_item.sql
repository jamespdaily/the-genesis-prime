-- What a crafted weapon or armor keeps beside its item row: one row for each item a craft made
-- with a power core. The item's guid is its key, and the guid stays the item's through every
-- move, mail, trade, sale and buy back, so the row is read wherever the item is and no move
-- writes it. No foreign key names the item: the item leaves character_item while it is in a
-- mail or a buyback list. None names the maker: the item outlives the maker's character.
--
-- `property_ids` and `charges` hold one value for each of the five entries of the item's
-- ItemStat: the property chosen, 0 for an entry that is no crafting socket, and the clicks of
-- the socket's charge.
create table "character".crafted_item (
  item_guid bigint not null,
  core_item2_id integer not null,
  property_ids integer[] not null,
  charges smallint[] not null,
  charge_step smallint not null,
  split smallint not null,
  crafter_character_id bigint not null,
  constraint crafted_item_pkey primary key (item_guid),
  constraint crafted_item_core_is_an_item check (core_item2_id between 1 and 262143),
  constraint crafted_item_holds_five_properties check (
    cardinality(property_ids) = 5
    and array_position(property_ids, null) is null
    and 0 <= all (property_ids)
    and 254 >= all (property_ids)),
  constraint crafted_item_holds_five_charges_in_range check (
    cardinality(charges) = 5
    and array_position(charges, null) is null
    and -512 <= all (charges)
    and 512 >= all (charges)),
  constraint crafted_item_charge_step_is_in_range check (charge_step between 1 and 512),
  constraint crafted_item_split_is_a_byte check (split between 0 and 255),
  constraint crafted_item_maker_is_a_character check (crafter_character_id > 0)
);
comment on table "character".crafted_item is 'What a crafted item keeps beside its item row, one row for each.';
comment on column "character".crafted_item.item_guid is 'The item''s guid, the same wherever the item is.';
comment on column "character".crafted_item.core_item2_id is 'The Item2 row of the power core the item was made with.';
comment on column "character".crafted_item.property_ids is 'The UnitProperty2 chosen for each of five stat entries, 0 for none.';
comment on column "character".crafted_item.charges is 'The clicks of charge of each of five stat entries.';
comment on column "character".crafted_item.charge_step is 'What one click of charge was worth when the item was made.';
comment on column "character".crafted_item.split is 'The Assault and Support split: 0 all to Assault, 255 all to Support.';
comment on column "character".crafted_item.crafter_character_id is 'The character that made the item, which may since be deleted.';
