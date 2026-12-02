-- The crafting recipes a character has learned, one row for each recipe. A character that
-- learned none has no row.
--
-- The check names the one limit the table keeps: a recipe's id is above 0. Whether a recipe
-- exists is not decided here.
create table character_schematic (
  character_id bigint not null,
  tradeskill_schematic2_id integer not null,
  constraint character_schematic_pkey primary key (character_id, tradeskill_schematic2_id),
  constraint character_schematic_character_exists
    foreign key (character_id) references character (character_id) on delete cascade,
  constraint character_schematic_id_is_positive
    check (tradeskill_schematic2_id > 0)
);
comment on table character_schematic is 'The crafting recipes a character has learned, one row for each recipe.';
comment on column character_schematic.tradeskill_schematic2_id is 'The recipe, as the client''s recipe table numbers it; whether a recipe exists is not decided here.';
