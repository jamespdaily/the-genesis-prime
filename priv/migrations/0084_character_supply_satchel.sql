-- The crafting materials a character holds in its supply satchel, one row for each material
-- that was ever put in it.
--
-- A row is the material's id (the client's TradeskillMaterial row, of which its satchel holds
-- one count for each id below 512) and the count it holds, which the client sends and keeps in
-- 16 bits. A count of 0 stays as a row: the material is emptied, not forgotten. A save writes
-- the rows of the materials it changes, in the transaction that saves the drop or the
-- purchase that raised them.
create table character_supply_satchel (
  character_id bigint not null,
  material_id integer not null,
  count integer not null,
  constraint character_supply_satchel_pkey primary key (character_id, material_id),
  constraint character_supply_satchel_character_exists
    foreign key (character_id) references character (character_id) on delete cascade,
  constraint character_supply_satchel_material_below_512
    check (material_id between 0 and 511),
  constraint character_supply_satchel_count_fits_16_bits
    check (count between 0 and 65535)
);
comment on table character_supply_satchel is 'The crafting materials a character holds in its supply satchel, one row for each material it has held; the satchel the client is sent at a play is these rows, in material id order.';
comment on column character_supply_satchel.material_id is 'The material the count is of, from 0 to 511: the satchel holds one count for each of 512 materials.';
comment on column character_supply_satchel.count is 'How many of the material the satchel holds, from 0 to 65535 (16 bits on the wire); 0 means emptied.';
