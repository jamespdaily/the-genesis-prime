-- Where the circle of a hidden variant of a grid recipe lies for one character. The server
-- chooses the place inside the zone the client draws, when the character first needs it, and
-- the row keeps it: a circle a player has seen stays where it was.
create table "character".character_hidden_centre (
  character_id bigint not null,
  tradeskill_schematic2_id integer not null,
  centre_x real not null,
  centre_y real not null,
  constraint character_hidden_centre_pkey primary key (character_id, tradeskill_schematic2_id),
  constraint character_hidden_centre_character_exists
    foreign key (character_id) references "character".character (character_id) on delete cascade,
  constraint character_hidden_centre_schematic_is_positive
    check (tradeskill_schematic2_id > 0),
  constraint character_hidden_centre_is_near_the_grid
    check (centre_x between -1000 and 1000 and centre_y between -1000 and 1000)
);

comment on table "character".character_hidden_centre is
  'Where each hidden recipe a character has tried for lies on the crafting grid.';
comment on column "character".character_hidden_centre.tradeskill_schematic2_id is
  'The hidden recipe, as the client''s recipe table numbers it; whether a recipe exists is not decided here.';
comment on column "character".character_hidden_centre.centre_x is
  'The middle of the recipe''s circle on the grid''s X axis; the 32-bit float the client is sent.';
comment on column "character".character_hidden_centre.centre_y is
  'The middle of the recipe''s circle on the grid''s Y axis; the 32-bit float the client is sent.';

-- How near the edge of a hidden circle a finished craft's marker is told hot, and how near warm.
insert into game_number_name (name, unit) values
  ('craft_hot_distance', 'units'),
  ('craft_warm_distance', 'units');

insert into game_number (name, value, unit, source) values
  ('craft_hot_distance', 1.0, 'units', 'server_choice'),
  ('craft_warm_distance', 2.5, 'units', 'server_choice');

alter table game_number
  add constraint game_number_craft_hint_distances_are_positive
    check (name not in ('craft_hot_distance', 'craft_warm_distance') or value > 0);
