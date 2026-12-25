-- The grid craft a character has started and not yet finished or abandoned: at most one row for
-- each character, because the client holds one current craft.
--
-- A start inserts the row in the transaction that takes the materials. An additive moves the
-- marker in the transaction that takes its credits. A finish deletes the row in the transaction
-- that gives the item and the experience, and an abandon deletes it alone.
--
-- `craft_id` names one start and is never given again, so a write that was meant for an earlier
-- craft matches no row of a later one, even when both are of the same recipe. Every write names
-- the craft id and the additive count it was decided on.
create table "character".character_current_craft (
  character_id bigint not null,
  craft_id bigint generated always as identity,
  tradeskill_schematic2_id integer not null,
  craft_count integer not null,
  additive_count integer not null,
  marker_x real not null,
  marker_y real not null,
  constraint character_current_craft_pkey primary key (character_id),
  constraint character_current_craft_character_exists
    foreign key (character_id) references "character".character (character_id) on delete cascade,
  constraint character_current_craft_schematic_is_positive
    check (tradeskill_schematic2_id > 0),
  constraint character_current_craft_count_is_1_to_10
    check (craft_count between 1 and 10),
  constraint character_current_craft_additive_count_is_not_negative
    check (additive_count >= 0),
  constraint character_current_craft_marker_is_near_the_grid
    check (marker_x between -1000 and 1000 and marker_y between -1000 and 1000)
);

comment on table "character".character_current_craft is
  'The grid craft a character has started and not yet finished or abandoned; a character with none has no row.';
comment on column "character".character_current_craft.craft_id is
  'The one start this row is of; a later craft of the same character gets another id.';
comment on column "character".character_current_craft.tradeskill_schematic2_id is
  'The recipe started, as the client''s recipe table numbers it; whether a recipe exists is not decided here.';
comment on column "character".character_current_craft.craft_count is
  'How many times the recipe is made at the finish.';
comment on column "character".character_current_craft.additive_count is
  'How many additives were added since the start.';
comment on column "character".character_current_craft.marker_x is
  'Where the marker lies on the grid''s X axis, 0 at the start; the 32-bit float the client is sent.';
comment on column "character".character_current_craft.marker_y is
  'Where the marker lies on the grid''s Y axis, 0 at the start; the 32-bit float the client is sent.';
