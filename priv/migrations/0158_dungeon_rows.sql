-- The dungeons and built expeditions: their entrances, events, goals, doors, pads, walks and the
-- creatures that stand for a time.

insert into content.content_source (name) values ('bezgelor'), ('bezgelor_guess');

create table content.dungeon (
  world_id integer not null,
  start_location_id integer not null,
  exit_creature_id integer not null,
  clicked boolean not null,
  circle_x double precision,
  circle_z double precision,
  circle_radius double precision,
  circle_source text,
  fall_height double precision,
  fall_height_source text,
  finder_map_id integer,
  source text not null,
  constraint dungeon_pkey primary key (world_id),
  constraint dungeon_finder_map_is_one_dungeons unique (finder_map_id),
  constraint dungeon_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint dungeon_circle_source_is_a_content_source
    foreign key (circle_source) references content.content_source (name),
  constraint dungeon_fall_height_source_is_a_content_source
    foreign key (fall_height_source) references content.content_source (name),
  constraint dungeon_ids_are_positive check (
    world_id > 0 and start_location_id > 0 and exit_creature_id > 0 and finder_map_id > 0),
  constraint dungeon_circle_is_whole_with_its_source check (
    num_nulls(circle_x, circle_z, circle_radius, circle_source) in (0, 4)),
  constraint dungeon_circle_radius_is_positive check (circle_radius > 0),
  constraint dungeon_only_a_walked_entrance_has_a_circle check (
    not clicked or circle_radius is null),
  constraint dungeon_fall_height_has_its_source check (
    (fall_height is null) = (fall_height_source is null))
);

create table content.dungeon_entrance (
  creature_id integer not null,
  world_id integer not null,
  position integer not null,
  return_location_id integer not null,
  faction_id integer,
  source text not null,
  constraint dungeon_entrance_pkey primary key (creature_id),
  constraint dungeon_entrance_position_is_one_of_its_dungeon unique (world_id, position),
  constraint dungeon_entrance_dungeon_is_stored
    foreign key (world_id) references content.dungeon (world_id),
  constraint dungeon_entrance_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint dungeon_entrance_numbers_are_positive check (
    creature_id > 0 and position > 0 and return_location_id > 0),
  constraint dungeon_entrance_faction_is_a_players check (faction_id in (166, 167))
);

create table content.dungeon_event (
  event_id integer not null,
  world_id integer not null,
  timer_objective_id integer,
  timer_within_ms integer,
  medal_bronze integer,
  medal_silver integer,
  medal_gold integer,
  medal_source text,
  source text not null,
  constraint dungeon_event_pkey primary key (event_id),
  constraint dungeon_event_dungeon_is_stored
    foreign key (world_id) references content.dungeon (world_id),
  constraint dungeon_event_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint dungeon_event_medal_source_is_a_content_source
    foreign key (medal_source) references content.content_source (name),
  constraint dungeon_event_numbers_are_positive check (
    event_id > 0 and timer_objective_id > 0 and timer_within_ms > 0),
  constraint dungeon_event_timer_is_whole check (
    (timer_objective_id is null) = (timer_within_ms is null)),
  constraint dungeon_event_medals_are_whole_with_their_source check (
    num_nulls(medal_bronze, medal_silver, medal_gold, medal_source) in (0, 4)),
  constraint dungeon_event_medals_rise check (
    0 < medal_bronze and medal_bronze < medal_silver and medal_silver < medal_gold)
);

create table content.dungeon_goal (
  objective_id integer not null,
  event_id integer not null,
  step integer,
  position integer not null,
  kind text not null,
  creature_ids integer[] not null default '{}',
  creature_source text,
  location_id integer,
  location_source text,
  area_zone_id integer,
  area_x double precision,
  area_z double precision,
  area_radius double precision,
  area_source text,
  spent boolean not null default false,
  held boolean not null default false,
  walker_id integer,
  walk_mark text,
  opens_with_id integer,
  opens_after_id integer,
  source text not null,
  constraint dungeon_goal_pkey primary key (objective_id),
  constraint dungeon_goal_is_one_of_its_event unique (event_id, objective_id),
  constraint dungeon_goal_position_is_one_of_its_step
    unique nulls not distinct (event_id, step, position),
  constraint dungeon_goal_event_is_stored
    foreign key (event_id) references content.dungeon_event (event_id),
  constraint dungeon_goal_opens_with_a_goal_of_its_event
    foreign key (event_id, opens_with_id)
    references content.dungeon_goal (event_id, objective_id),
  constraint dungeon_goal_opens_after_a_goal_of_its_event
    foreign key (event_id, opens_after_id)
    references content.dungeon_goal (event_id, objective_id),
  constraint dungeon_goal_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint dungeon_goal_creature_source_is_a_content_source
    foreign key (creature_source) references content.content_source (name),
  constraint dungeon_goal_location_source_is_a_content_source
    foreign key (location_source) references content.content_source (name),
  constraint dungeon_goal_area_source_is_a_content_source
    foreign key (area_source) references content.content_source (name),
  constraint dungeon_goal_numbers_are_positive check (
    objective_id > 0 and step > 0 and position > 0 and location_id > 0
    and area_zone_id > 0 and area_radius > 0),
  constraint dungeon_goal_area_circle_is_whole check (
    num_nulls(area_x, area_z, area_radius) in (0, 3)),
  constraint dungeon_goal_area_is_one_thing_with_its_source check (
    num_nonnulls(area_zone_id, area_radius) = num_nonnulls(area_source)),
  constraint dungeon_goal_only_an_arrival_has_an_area check (
    area_source is null or kind = 'arrived'),
  constraint dungeon_goal_kind_is_known check (
    kind in ('counted', 'named', 'used', 'used_of', 'arrived', 'walked')),
  constraint dungeon_goal_only_a_goal_that_names_creatures_has_some check (
    (kind in ('named', 'used_of')) = (cardinality(creature_ids) > 0)),
  constraint dungeon_goal_creatures_are_positive check (0 < all (creature_ids)),
  constraint dungeon_goal_creatures_have_their_source check (
    (cardinality(creature_ids) > 0) = (creature_source is not null)),
  constraint dungeon_goal_only_an_arrival_has_a_place check (
    location_id is null or kind = 'arrived'),
  constraint dungeon_goal_place_has_its_source check (
    (location_id is null) = (location_source is null)),
  constraint dungeon_goal_only_named_uses_are_spent check (not spent or kind = 'used_of'),
  constraint dungeon_goal_only_a_goal_of_units_is_held check (
    not held or kind not in ('arrived', 'walked')),
  constraint dungeon_goal_mark_is_whole check ((walker_id is null) = (walk_mark is null)),
  constraint dungeon_goal_mark_is_known check (walk_mark in ('pause', 'end')),
  constraint dungeon_goal_a_walked_goal_has_a_mark check (
    kind <> 'walked' or walker_id is not null),
  constraint dungeon_goal_only_a_bonus_waits_for_one_goal check (
    num_nonnulls(step, opens_with_id, opens_after_id) <= 1),
  constraint dungeon_goal_waits_for_another check (
    opens_with_id <> objective_id and opens_after_id <> objective_id)
);

create table content.dungeon_pad (
  creature_id integer not null,
  world_id integer not null,
  landing_location_id integer not null,
  after_goal_id integer,
  source text not null,
  constraint dungeon_pad_pkey primary key (world_id, creature_id),
  constraint dungeon_pad_dungeon_is_stored
    foreign key (world_id) references content.dungeon (world_id),
  constraint dungeon_pad_waits_for_a_goal
    foreign key (after_goal_id) references content.dungeon_goal (objective_id),
  constraint dungeon_pad_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint dungeon_pad_ids_are_positive check (creature_id > 0 and landing_location_id > 0)
);

create table content.dungeon_door (
  event_id integer not null,
  creature_id integer not null,
  prop bigint not null,
  used_creature_id integer,
  source text not null,
  constraint dungeon_door_pkey primary key (event_id, creature_id, prop),
  constraint dungeon_door_event_is_stored
    foreign key (event_id) references content.dungeon_event (event_id),
  constraint dungeon_door_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint dungeon_door_numbers_are_ids check (
    creature_id > 0 and prop >= 0 and used_creature_id > 0),
  constraint dungeon_door_only_a_door_of_a_prop_opens_by_a_use check (
    used_creature_id is null or prop > 0)
);

create table content.dungeon_door_goal (
  event_id integer not null,
  creature_id integer not null,
  prop bigint not null,
  objective_id integer not null,
  source text not null,
  constraint dungeon_door_goal_pkey primary key (event_id, creature_id, prop, objective_id),
  constraint dungeon_door_goal_door_is_stored
    foreign key (event_id, creature_id, prop)
    references content.dungeon_door (event_id, creature_id, prop),
  constraint dungeon_door_goal_is_a_goal_of_its_event
    foreign key (event_id, objective_id)
    references content.dungeon_goal (event_id, objective_id),
  constraint dungeon_door_goal_source_is_a_content_source
    foreign key (source) references content.content_source (name)
);

create table content.dungeon_walk (
  event_id integer not null,
  creature_id integer not null,
  opens_goal_id integer not null,
  with_group boolean not null,
  source text not null,
  constraint dungeon_walk_pkey primary key (event_id, creature_id),
  constraint dungeon_walk_opens_with_a_goal_of_its_event
    foreign key (event_id, opens_goal_id)
    references content.dungeon_goal (event_id, objective_id),
  constraint dungeon_walk_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint dungeon_walk_creature_is_positive check (creature_id > 0)
);

-- A goal is done at a mark of a walk that opens with it, so the two rows name each other.
alter table content.dungeon_goal
  add constraint dungeon_goal_mark_is_on_a_walk_of_its_event
    foreign key (event_id, walker_id)
    references content.dungeon_walk (event_id, creature_id)
    deferrable initially deferred;

create table content.dungeon_walk_part (
  event_id integer not null,
  creature_id integer not null,
  position integer not null,
  spline_id integer,
  location_id integer,
  pause_ms integer,
  source text not null,
  constraint dungeon_walk_part_pkey primary key (event_id, creature_id, position),
  constraint dungeon_walk_part_walk_is_stored
    foreign key (event_id, creature_id)
    references content.dungeon_walk (event_id, creature_id),
  constraint dungeon_walk_part_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint dungeon_walk_part_is_one_thing check (
    num_nonnulls(spline_id, location_id, pause_ms) = 1),
  constraint dungeon_walk_part_numbers_are_positive check (
    position > 0 and spline_id > 0 and location_id > 0 and pause_ms > 0)
);

create table content.dungeon_walk_ambush (
  event_id integer not null,
  creature_id integer not null,
  position integer not null,
  node_event_id integer not null,
  ambusher_ids integer[] not null,
  at_most_ms integer not null,
  at_most_source text not null,
  source text not null,
  constraint dungeon_walk_ambush_pkey
    primary key (event_id, creature_id, position, node_event_id),
  constraint dungeon_walk_ambush_part_is_stored
    foreign key (event_id, creature_id, position)
    references content.dungeon_walk_part (event_id, creature_id, position),
  constraint dungeon_walk_ambush_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint dungeon_walk_ambush_at_most_source_is_a_content_source
    foreign key (at_most_source) references content.content_source (name),
  constraint dungeon_walk_ambush_has_ambushers check (
    cardinality(ambusher_ids) > 0 and 0 < all (ambusher_ids)),
  constraint dungeon_walk_ambush_numbers_are_positive check (
    node_event_id > 0 and at_most_ms > 0)
);

create table content.dungeon_window (
  event_id integer not null,
  creature_id integer not null,
  from_goal_id integer,
  until_goal_id integer,
  source text not null,
  constraint dungeon_window_pkey primary key (event_id, creature_id),
  constraint dungeon_window_opens_with_a_goal_of_its_event
    foreign key (event_id, from_goal_id)
    references content.dungeon_goal (event_id, objective_id),
  constraint dungeon_window_shuts_with_a_goal_of_its_event
    foreign key (event_id, until_goal_id)
    references content.dungeon_goal (event_id, objective_id),
  constraint dungeon_window_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint dungeon_window_creature_is_positive check (creature_id > 0),
  constraint dungeon_window_has_two_ends_or_one check (
    num_nonnulls(from_goal_id, until_goal_id) > 0 and from_goal_id <> until_goal_id)
);

comment on table content.dungeon is 'One dungeon or built expedition: the world that keeps a copy for a group, with how a player enters and leaves it.';
comment on column content.dungeon.world_id is 'The World id of the dungeon.';
comment on column content.dungeon.start_location_id is 'The WorldLocation2 id a player enters it at.';
comment on column content.dungeon.exit_creature_id is 'The Creature2 id of the portal inside that leads out.';
comment on column content.dungeon.clicked is 'Whether its entrances are clicked, not walked into.';
comment on column content.dungeon.circle_x is 'For a walked entrance with a circle of its own, the centre of it, west to east.';
comment on column content.dungeon.circle_z is 'The centre of the circle, north to south.';
comment on column content.dungeon.circle_radius is 'The radius of the circle on the ground; null for the hit radius of the portal.';
comment on column content.dungeon.circle_source is 'Where the circle comes from.';
comment on column content.dungeon.fall_height is 'The height below which a player is moved to the start; null for no pit.';
comment on column content.dungeon.fall_height_source is 'Where the fall height comes from.';
comment on column content.dungeon.finder_map_id is 'The MatchingGameMap id the group finder queues for it by; null for none.';
comment on column content.dungeon.source is 'Where its start, exit, way of entry and finder map come from.';

comment on table content.dungeon_entrance is 'One portal outside that leads into a dungeon.';
comment on column content.dungeon_entrance.creature_id is 'The Creature2 id of the portal.';
comment on column content.dungeon_entrance.world_id is 'The dungeon it leads into.';
comment on column content.dungeon_entrance.position is 'Its order among the entrances of its dungeon; a faction is returned to its first.';
comment on column content.dungeon_entrance.return_location_id is 'The WorldLocation2 id beside it, which a player is returned to.';
comment on column content.dungeon_entrance.faction_id is 'The Faction2 id of the players returned there; null for both factions.';
comment on column content.dungeon_entrance.source is 'Where the portal and its return place come from.';

comment on table content.dungeon_event is 'The public event of a dungeon or built expedition, with its time limit and medals.';
comment on column content.dungeon_event.event_id is 'The PublicEvent id.';
comment on column content.dungeon_event.world_id is 'The dungeon whose event it is.';
comment on column content.dungeon_event.timer_objective_id is 'The PublicEventObjective id that succeeds when the event ends in time; null for none.';
comment on column content.dungeon_event.timer_within_ms is 'The event ends in time when it ends in less than this.';
comment on column content.dungeon_event.medal_bronze is 'The points at which the bronze medal shows as reached; null for no medals.';
comment on column content.dungeon_event.medal_silver is 'The points of the silver medal.';
comment on column content.dungeon_event.medal_gold is 'The points of the gold medal.';
comment on column content.dungeon_event.medal_source is 'Where the medal points come from.';
comment on column content.dungeon_event.source is 'Where the event and its time limit come from.';

comment on table content.dungeon_goal is 'One goal of a dungeon event: a step of it, or a bonus goal beside the steps.';
comment on column content.dungeon_goal.objective_id is 'The PublicEventObjective id.';
comment on column content.dungeon_goal.event_id is 'The PublicEvent id.';
comment on column content.dungeon_goal.step is 'Its step, which opens when every step before it has succeeded; null for a bonus goal.';
comment on column content.dungeon_goal.position is 'Its order among the goals of its step, or among the bonus goals, which are judged in this order.';
comment on column content.dungeon_goal.kind is 'What finishes it: counted for kills of its target group, named for deaths of named creatures, used for uses of its target group, used_of for uses of named creatures, arrived for players at a place, walked for a creature reaching a point of its walk.';
comment on column content.dungeon_goal.creature_ids is 'The Creature2 ids of a named or used_of goal, in order.';
comment on column content.dungeon_goal.creature_source is 'Where those creatures come from.';
comment on column content.dungeon_goal.location_id is 'For an arrival, the WorldLocation2 id in place of the one its objective names.';
comment on column content.dungeon_goal.location_source is 'Where that place comes from.';
comment on column content.dungeon_goal.area_zone_id is 'For an arrival, a WorldZone id that counts beside the circle of its place.';
comment on column content.dungeon_goal.area_x is 'For an arrival, the centre of a further circle that counts, west to east.';
comment on column content.dungeon_goal.area_z is 'The centre of the further circle, north to south.';
comment on column content.dungeon_goal.area_radius is 'The radius of the further circle on the ground.';
comment on column content.dungeon_goal.area_source is 'Where the further area comes from.';
comment on column content.dungeon_goal.spent is 'Whether a counted unit of a used_of goal leaves every sight until the copy is new.';
comment on column content.dungeon_goal.held is 'Whether the stored units of the goal appear only when it opens.';
comment on column content.dungeon_goal.walker_id is 'The Creature2 id of a walk: a walked goal is done at the mark, and any other goal opens only once the walk has reached it.';
comment on column content.dungeon_goal.walk_mark is 'pause for a pause of the walk passed, end for the walk over.';
comment on column content.dungeon_goal.opens_with_id is 'For a bonus goal, the goal it opens with; null with opens_after_id for the start of the event.';
comment on column content.dungeon_goal.opens_after_id is 'For a bonus goal, the goal whose success opens it.';
comment on column content.dungeon_goal.source is 'Where its place in the order, what opens it, what finishes it and the hold of its units come from; server_choice where any of them is a choice of this server.';

comment on table content.dungeon_pad is 'One object whose use moves its user within the copy: a teleport pad or a lift.';
comment on column content.dungeon_pad.creature_id is 'The Creature2 id of the object.';
comment on column content.dungeon_pad.world_id is 'The dungeon it stands in.';
comment on column content.dungeon_pad.landing_location_id is 'The WorldLocation2 id it moves its user to.';
comment on column content.dungeon_pad.after_goal_id is 'The goal it waits for; null for one that is open from the start.';
comment on column content.dungeon_pad.source is 'Where the pad and its landing come from.';

comment on table content.dungeon_door is 'A door of a dungeon that its event opens and shuts.';
comment on column content.dungeon_door.event_id is 'The PublicEvent id.';
comment on column content.dungeon_door.creature_id is 'The Creature2 id of the door.';
comment on column content.dungeon_door.prop is 'The prop of the area files the one unit claims; 0 for every unit of the creature.';
comment on column content.dungeon_door.used_creature_id is 'The Creature2 id whose use opens it; null for a door that opens by goals.';
comment on column content.dungeon_door.source is 'Where the door, its prop and the use that opens it come from.';

comment on table content.dungeon_door_goal is 'A goal that must succeed for a door to open; a door with none, and no use, stands open.';
comment on column content.dungeon_door_goal.event_id is 'The PublicEvent id.';
comment on column content.dungeon_door_goal.creature_id is 'The Creature2 id of the door.';
comment on column content.dungeon_door_goal.prop is 'The prop of the door.';
comment on column content.dungeon_door_goal.objective_id is 'The goal it waits for.';
comment on column content.dungeon_door_goal.source is 'Where the rule comes from.';

comment on table content.dungeon_walk is 'A walk a creature makes once in a run.';
comment on column content.dungeon_walk.event_id is 'The PublicEvent id.';
comment on column content.dungeon_walk.creature_id is 'The Creature2 id of the walker.';
comment on column content.dungeon_walk.opens_goal_id is 'The walk starts when this goal is open.';
comment on column content.dungeon_walk.with_group is 'Whether the walker stops while no living player is close to it.';
comment on column content.dungeon_walk.source is 'Where the walk comes from.';

comment on table content.dungeon_walk_part is 'One part of a walk, in order.';
comment on column content.dungeon_walk_part.event_id is 'The PublicEvent id.';
comment on column content.dungeon_walk_part.creature_id is 'The Creature2 id of the walker.';
comment on column content.dungeon_walk_part.position is 'Its order in the walk.';
comment on column content.dungeon_walk_part.spline_id is 'The Spline2 id walked; null for another kind of part.';
comment on column content.dungeon_walk_part.location_id is 'The WorldLocation2 id walked straight to; null for another kind of part.';
comment on column content.dungeon_walk_part.pause_ms is 'How long the walker stands still; null for another kind of part.';
comment on column content.dungeon_walk_part.source is 'Where the part comes from.';

comment on table content.dungeon_walk_ambush is 'A stop of a walker at a node of its spline until the ambushers are dead.';
comment on column content.dungeon_walk_ambush.event_id is 'The PublicEvent id.';
comment on column content.dungeon_walk_ambush.creature_id is 'The Creature2 id of the walker.';
comment on column content.dungeon_walk_ambush.position is 'The position of the spline part.';
comment on column content.dungeon_walk_ambush.node_event_id is 'The eventId of the node the walker stops at.';
comment on column content.dungeon_walk_ambush.ambusher_ids is 'The Creature2 ids that lie in wait, which stand only from the arrival of the walker.';
comment on column content.dungeon_walk_ambush.at_most_ms is 'The longest the walker waits.';
comment on column content.dungeon_walk_ambush.at_most_source is 'Where that limit comes from.';
comment on column content.dungeon_walk_ambush.source is 'Where the ambush comes from.';

comment on table content.dungeon_window is 'The time in which a creature of a dungeon event stands.';
comment on column content.dungeon_window.event_id is 'The PublicEvent id.';
comment on column content.dungeon_window.creature_id is 'The Creature2 id.';
comment on column content.dungeon_window.from_goal_id is 'It stands from when this goal is open; null for the start of the event.';
comment on column content.dungeon_window.until_goal_id is 'It leaves when this goal is open; null for good.';
comment on column content.dungeon_window.source is 'Where the window comes from.';

-- Built: the Ruins of Kel Voreth (World 1336), Stormtalon's Lair (382), the Sanctuary of the
-- Swordmaiden (1271), Skullcano (1263), Infestation (1232) and Fragment Zero (3180). Infestation
-- and Fragment Zero are expeditions: World type 1, which most quest worlds have.
-- Starts: WorldLocation2 40297, 17697, 17870, 49654 and 48725 are bezgelor's values, marked
-- guesses, the last from NexusForever's world data; 34428, the row before the Sanctuary's three
-- wing entrances 34429 to 34431 on the ground, is this project's guess.
-- Entry: walked into, but for Skullcano's boat (Creature2.32444), Infestation's two shuttles
-- (Creature2.22988) and Fragment Zero's four transports (Creature2.68961, Creature2.68961.click),
-- which are clicked. Each exit (Creature2.40771, Creature2.40770, 41148, 40772, Creature2.22806,
-- Creature2.69013) casts its activate spell, and the server moves the player when it finishes.
-- Fragment Zero's exit stands from the start.
-- Circles: Stormtalon's Lair's is from bezgelor's testers and the Sanctuary's is this project's
-- guess; Kel Voreth's entrance asks within its portal's own hit radius.
-- The pit: the Sanctuary's temple stands in a pit whose ground is at -1156.6, and its lowest
-- platform is near -858 (the client's map files); -900 is this project's guess.
-- Finder maps: MatchingGameMap.dungeons. Infestation's rows (74, 81, 117) and Fragment Zero's
-- (72, 79, 115) have no match type 1, which is what the finder queues for.
insert into content.dungeon
  (world_id, start_location_id, exit_creature_id, clicked, circle_x, circle_z, circle_radius, circle_source, fall_height, fall_height_source, finder_map_id, source)
values
  (382, 17697, 40770, false, 5592.87, -1783.6, 2.5, 'bezgelor', null, null, 10, 'bezgelor_guess'),
  (1232, 49654, 22806, true, null, null, null, null, null, null, null, 'bezgelor_guess'),
  (1263, 17870, 40772, true, null, null, null, null, null, null, 8, 'bezgelor_guess'),
  (1271, 34428, 41148, false, 549.6, -3801.0, 4.0, 'server_choice', -900.0, 'server_choice', 12, 'server_choice'),
  (1336, 40297, 40771, false, null, null, null, null, null, null, 11, 'bezgelor_guess'),
  (3180, 48725, 69013, true, null, null, null, null, null, null, null, 'bezgelor_guess');

-- Return places: WorldLocation2 24997, 12676, 32913, 45623, 16585 and 28998, beside each
-- entrance and outside it: this project's guesses, because no column names a row's purpose.
-- Infestation has one for each faction, beside that faction's shuttle. Fragment Zero has two
-- transports for each faction, with rows 49362, 49361, 49337 and 49363; that a faction's first is
-- Deradune's or Algoroc's is a guess.
insert into content.dungeon_entrance
  (creature_id, world_id, position, return_location_id, faction_id, source)
values
  (23700, 382, 1, 12676, null, 'server_choice'),
  (22988, 1232, 1, 16585, 167, 'server_choice'),
  (36831, 1232, 2, 28998, 166, 'server_choice'),
  (32444, 1263, 1, 45623, null, 'server_choice'),
  (52411, 1271, 1, 32913, null, 'server_choice'),
  (33528, 1336, 1, 24997, null, 'server_choice'),
  (68961, 3180, 1, 49362, 166, 'server_choice'),
  (69029, 3180, 2, 49361, 166, 'server_choice'),
  (69012, 3180, 3, 49337, 167, 'server_choice'),
  (69030, 3180, 4, 49363, 167, 'server_choice');

-- The events: Kel Voreth's (PublicEvent 161), Stormtalon's Lair's (145), the Sanctuary's (166),
-- Skullcano's (148), Infestation's (95) and Fragment Zero's (680).
-- Time limits: 3202, 3201, 3204 and 3203 read "within 40 minutes", "within 40 minutes", "within
-- 60 minutes" and "within 45 minutes", and Infestation's 4703 is 18 minutes and Fragment Zero's
-- 4690 30 minutes by their rows' failure time. That the limit itself is too late is a guess;
-- bezgelor still gives the bonus at it.
-- Medals: the points are bezgelor's guess. With none, the client shows each medal as reached
-- (DungeonMedals.lua, `nPoints >= nBronze`). Infestation's rows give no medal points.
insert into content.dungeon_event
  (event_id, world_id, timer_objective_id, timer_within_ms, medal_bronze, medal_silver, medal_gold, medal_source, source)
values
  (95, 1232, 4703, 1080000, null, null, null, null, 'client'),
  (145, 382, 3201, 2400000, 1500, 6000, 7600, 'bezgelor_guess', 'client'),
  (148, 1263, 3203, 2700000, 6300, 8800, 10600, 'bezgelor_guess', 'client'),
  (161, 1336, 3202, 2400000, 4250, 6750, 8350, 'bezgelor_guess', 'client'),
  (166, 1271, 3204, 3600000, 9400, 11600, 14300, 'bezgelor_guess', 'client'),
  (680, 3180, 4690, 1800000, null, null, null, null, 'client');

-- The order of the goals is retail guides' and bezgelor's: no row gives one, since no objective
-- has a parent or a display order. The goals' texts agree: 445 says the Blood Pit is fought
-- through first, 313 "gain access to the summoning area". Fragment Zero's order is bezgelor's
-- guess, and so is Infestation's, made simpler here: bezgelor opens the breaches when a player goes
-- down into the Cargo Bay. The Sanctuary's second step takes its bosses in any order (bezgelor).
-- 445's row names TargetGroup 3972, a group of races (184 and 278) that holds the three bosses
-- too, so its creatures are bezgelor's four pit creatures (a guess).
-- 449: Creature2 32531 and 32533 are described "e449 - Forgemaster Trogun - Normal / Veteran".
-- 314 ends with the death of Stormtalon (17163), and 324 is Mordechai by name (24489, 24895).
-- Infestation: 1438's row names no place, and its circle is WorldLocation2 32902's, that the row
-- gives it this use a guess; the breaches and the parasites are held until their step (guesses,
-- bezgelor's).
-- Fragment Zero: no source on record says that the ambushers of 4425 are held until its step, so
-- that counts as this server's choice. 4421 and 4420 are done at Jo's and Syrus's own spots
-- (WorldLocation2 48716 and 48726), not at their rows' places; 4641 and 4642 are talks, done as
-- uses of the unit.
-- That 4655 ends with Captain Hugo's pause at his door, 4641 waits for him at the airlock and
-- 4447 ends as he reaches the ship is this project's reading of the goals' texts; the client
-- leaves what completes 4655 and 4447 to the server (PublicEventObjective.type_25).
-- Bonus goals (PublicEvent.680.optional_rows): the Skeech hunt is open from the start and the
-- eggs and recordings from Jo, the crates from the Biomatics airlock and the panels from the
-- chamber behind it (bezgelor's). The tiers of 50, 100 and 200 Skeech open one after the other
-- (this project's guess: their TargetGroup holds only the level 6 Skeech). 4454 and 4455 open
-- at the moment 4448 does, whose recordings they name (a guess). A cargo crate (Creature2.67965)
-- is spent by its use and a recording (Creature2.68856, clicked as 0x140c48c00 says) stays for
-- the other players. The eggs (Creature2.68811) die to count, and the panels (Creature2.68856)
-- are used.
-- A goal's further area counts beside the circle of its marker, since the client gives each of
-- these a marker of radius 1 and no area, and a group can pass a marker by or wait away from it
-- at a shut door. All are guesses. WorldZone 4623, the Life-Overseer's Creche, holds the markers
-- of 4430 and 4443 on the way to Captain Hugo (bezgelor's). The circle of 1005 goes round the
-- hall of Infestation's first goal, 26 units wide, its middle 16.6 from the goal's marker
-- (bezgelor's). The circles of 4426 and 4427 are the middle of the Incubation's airlock, whose
-- doors stand 15.7 to each side of it, and that of 4429 the middle of the Biomatics' airlock,
-- whose doors stand 15.2 to each side of it (0148_fragment_zero_doors.sql; this project's).
insert into content.dungeon_goal
  (objective_id, event_id, step, position, kind, creature_ids, creature_source, location_id, location_source, area_zone_id, area_x, area_z, area_radius, area_source, spent, held, walker_id, walk_mark, opens_with_id, opens_after_id, source)
values
  (1005, 95, 1, 1, 'arrived', '{}', null, null, null, null, 0.03, 71.0, 50.0, 'bezgelor_guess', false, false, null, null, null, null, 'bezgelor_guess'),
  (228, 95, 2, 1, 'used', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (1007, 95, 3, 1, 'used', '{}', null, null, null, null, null, null, null, null, false, true, null, null, null, null, 'bezgelor_guess'),
  (1438, 95, 4, 1, 'arrived', '{}', null, 32902, 'server_choice', null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (230, 95, 5, 1, 'used', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (229, 95, 6, 1, 'named', '{22669}', 'server_choice', null, null, null, null, null, null, null, false, true, null, null, null, null, 'bezgelor_guess'),
  (1500, 95, 6, 2, 'named', '{26833}', 'server_choice', null, null, null, null, null, null, null, false, true, null, null, null, null, 'bezgelor_guess'),
  (312, 145, 1, 1, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor'),
  (313, 145, 2, 1, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor'),
  (314, 145, 3, 1, 'named', '{17163}', 'server_choice', null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor'),
  (322, 148, 1, 1, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor'),
  (323, 148, 2, 1, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor'),
  (324, 148, 3, 1, 'named', '{24489,24895}', 'server_choice', null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor'),
  (445, 161, 1, 1, 'named', '{51068,51069,50991,50992}', 'bezgelor_guess', null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor'),
  (444, 161, 2, 1, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor'),
  (446, 161, 3, 1, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor'),
  (449, 161, 4, 1, 'named', '{32531,32533}', 'client', null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor'),
  (479, 166, 1, 1, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor'),
  (480, 166, 2, 1, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor'),
  (483, 166, 2, 2, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor'),
  (486, 166, 2, 3, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor'),
  (492, 166, 3, 1, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor'),
  (4397, 680, 1, 1, 'arrived', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (4422, 680, 2, 1, 'arrived', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (4425, 680, 3, 1, 'named', '{67999,68000}', 'server_choice', null, null, null, null, null, null, null, false, true, null, null, null, null, 'server_choice'),
  (4426, 680, 4, 1, 'arrived', '{}', null, null, null, null, 9680.8, -6098.5, 16.0, 'server_choice', false, false, null, null, null, null, 'bezgelor_guess'),
  (4421, 680, 5, 1, 'arrived', '{}', null, 48716, 'server_choice', null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (4423, 680, 6, 1, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (4449, 680, 6, 2, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (4450, 680, 6, 3, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (4424, 680, 6, 4, 'used', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (4427, 680, 7, 1, 'arrived', '{}', null, null, null, null, 9680.8, -6098.5, 16.0, 'server_choice', false, false, null, null, null, null, 'bezgelor_guess'),
  (4429, 680, 8, 1, 'arrived', '{}', null, null, null, null, 10117.7, -6117.8, 16.0, 'server_choice', false, false, null, null, null, null, 'bezgelor_guess'),
  (4420, 680, 9, 1, 'arrived', '{}', null, 48726, 'server_choice', null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (4417, 680, 10, 1, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (4432, 680, 10, 2, 'used', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (4418, 680, 11, 1, 'arrived', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (4430, 680, 12, 1, 'arrived', '{}', null, null, null, 4623, null, null, null, 'bezgelor_guess', false, false, null, null, null, null, 'bezgelor_guess'),
  (4443, 680, 13, 1, 'arrived', '{}', null, null, null, 4623, null, null, null, 'bezgelor_guess', false, false, null, null, null, null, 'bezgelor_guess'),
  (4444, 680, 14, 1, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (4445, 680, 15, 1, 'used', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (4655, 680, 16, 1, 'walked', '{}', null, null, null, null, null, null, null, null, false, false, 68886, 'pause', null, null, 'server_choice'),
  (4446, 680, 17, 1, 'arrived', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (4641, 680, 18, 1, 'used', '{}', null, null, null, null, null, null, null, null, false, false, 68886, 'end', null, null, 'server_choice'),
  (4447, 680, 19, 1, 'walked', '{}', null, null, null, null, null, null, null, null, false, false, 68860, 'end', null, null, 'server_choice'),
  (4642, 680, 20, 1, 'used', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor_guess'),
  (4416, 680, null, 1, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, null, 'bezgelor'),
  (4584, 680, null, 2, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, 4416, 'server_choice'),
  (4585, 680, null, 3, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, 4584, 'server_choice'),
  (4586, 680, null, 4, 'counted', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, 4585, 'server_choice'),
  (4448, 680, null, 5, 'used_of', '{67967,67968}', 'server_choice', null, null, null, null, null, null, null, false, false, null, null, null, 4421, 'bezgelor'),
  (4454, 680, null, 6, 'used', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, 4421, 'server_choice'),
  (4455, 680, null, 7, 'used', '{}', null, null, null, null, null, null, null, null, false, false, null, null, null, 4421, 'server_choice'),
  (4632, 680, null, 8, 'named', '{68811,68812}', 'server_choice', null, null, null, null, null, null, null, false, false, null, null, null, 4421, 'bezgelor'),
  (4431, 680, null, 9, 'used_of', '{67965}', 'server_choice', null, null, null, null, null, null, null, true, false, null, null, 4429, null, 'bezgelor'),
  (4635, 680, null, 10, 'used', '{}', null, null, null, null, null, null, null, null, false, false, null, null, 4420, null, 'bezgelor');

-- The pads are the client's "Teleportation Pad" objects (Creature2 42801, 42803 and 42804,
-- Creature2.42801), one at the end of each wing of the Sanctuary. That a pad moves its user to
-- WorldLocation2 22069, outside the sanctum door, is this project's guess: the client's files
-- give no walk from the wings to the temple, and no row says how a player crossed.
-- The lift: Skullcano's "Hauling Platform Console" (Creature2.25368) moves its user to
-- WorldLocation2 18120, on the upper part, once PublicEventObjective 323 (Octog) is done: this
-- project's guesses, the ride of the platform not shown.
insert into content.dungeon_pad
  (creature_id, world_id, landing_location_id, after_goal_id, source)
values
  (25368, 1263, 18120, 323, 'server_choice'),
  (42801, 1271, 22069, null, 'server_choice'),
  (42803, 1271, 22069, null, 'server_choice'),
  (42804, 1271, 22069, null, 'server_choice');

-- The doors are stored units, each claiming a prop of the dungeon's area files. Which creature
-- stands at which prop and which step opens it are bezgelor's in Kel Voreth. Stormtalon's Lair's
-- stone walls take the client's names of their Creature2 rows ("e312 - Stone wall - Blade-Wind
-- Door"). The Sanctuary's temple door, what stands open in the Lair and the Sanctuary, which
-- creature each of Skullcano's doors is and when it opens are this project's guesses: the branch
-- doors are Creature2 32942, a cave door by its name, and the iris door 32943, "Mordechai Door".
-- Infestation's three doors are all Creature2 22494, so each names its prop, a guess by the
-- creature's name: the airlock opens after 228 (bezgelor, from a retail tester), the hallway's
-- after 1007 (bezgelor's guess), and the Medical Bay's at the use of the panel 22662, which the
-- client offers every player (prerequisite 1050). Fragment Zero's are the iris door Creature2
-- 65769, and which door prop each claims is this project's guess.
insert into content.dungeon_door
  (event_id, creature_id, prop, used_creature_id, source)
values
  (95, 22494, 1070889, null, 'server_choice'),
  (95, 22494, 1070904, 22662, 'server_choice'),
  (95, 22494, 2209465, null, 'server_choice'),
  (145, 35180, 0, null, 'client'),
  (145, 36078, 0, null, 'client'),
  (145, 36079, 0, null, 'server_choice'),
  (145, 40735, 0, null, 'server_choice'),
  (148, 32942, 0, null, 'server_choice'),
  (148, 32943, 0, null, 'server_choice'),
  (148, 44332, 0, null, 'server_choice'),
  (161, 32778, 0, null, 'bezgelor'),
  (161, 32779, 0, null, 'bezgelor'),
  (161, 34155, 0, null, 'bezgelor'),
  (161, 54221, 0, null, 'bezgelor'),
  (166, 29894, 0, null, 'server_choice'),
  (166, 39856, 0, null, 'server_choice'),
  (166, 44332, 0, null, 'server_choice'),
  (680, 65769, 16071773869041, null, 'server_choice'),
  (680, 65769, 16316587004913, null, 'server_choice'),
  (680, 65769, 46269688927220, null, 'server_choice'),
  (680, 65769, 46372768142324, null, 'server_choice'),
  (680, 65769, 52694960002010, null, 'server_choice'),
  (680, 65769, 52798039217114, null, 'server_choice');

insert into content.dungeon_door_goal
  (event_id, creature_id, prop, objective_id, source)
values
  (95, 22494, 1070889, 228, 'bezgelor'),
  (95, 22494, 2209465, 1007, 'bezgelor_guess'),
  (145, 35180, 0, 312, 'client'),
  (145, 36078, 0, 313, 'client'),
  (148, 32942, 0, 322, 'server_choice'),
  (148, 32943, 0, 323, 'server_choice'),
  (161, 32778, 0, 445, 'bezgelor'),
  (161, 32779, 0, 444, 'bezgelor'),
  (161, 54221, 0, 446, 'bezgelor'),
  (166, 29894, 0, 480, 'server_choice'),
  (166, 29894, 0, 483, 'server_choice'),
  (166, 29894, 0, 486, 'server_choice'),
  (680, 65769, 16071773869041, 4425, 'server_choice'),
  (680, 65769, 16316587004913, 4426, 'server_choice'),
  (680, 65769, 46269688927220, 4430, 'server_choice'),
  (680, 65769, 46372768142324, 4418, 'server_choice'),
  (680, 65769, 52694960002010, 4427, 'server_choice'),
  (680, 65769, 52798039217114, 4429, 'server_choice');

-- Walks go by the client's splines (World.3180.escort_splines): Captain Hugo from his cell to
-- the airlock (21838, 21841, then straight by WorldLocation2 48672 and 48529 to 49299), back to
-- the ship (21842, 21920), and the friendly Skeech (21412). No spline goes through the airlock:
-- the one straight line from 21841's end to 49299 passes through the wall beside the second door,
-- worked out from the client's models, where the way by those two rows crosses only the doors.
-- That 4655 comes right after he is found is worked out from the place its direction points to
-- (QuestDirection.2352). Which Creature2 stands when (Creature2.68860 has their descriptions),
-- and which Skeech lie in wait where, are guesses.
insert into content.dungeon_walk
  (event_id, creature_id, opens_goal_id, with_group, source)
values
  (680, 67991, 4422, false, 'server_choice'),
  (680, 68860, 4447, true, 'server_choice'),
  (680, 68886, 4655, false, 'server_choice');

insert into content.dungeon_walk_part
  (event_id, creature_id, position, spline_id, location_id, pause_ms, source)
values
  (680, 67991, 1, 21412, null, null, 'server_choice'),
  (680, 68860, 1, 21842, null, null, 'server_choice'),
  (680, 68860, 2, 21920, null, null, 'server_choice'),
  (680, 68886, 1, 21838, null, null, 'server_choice'),
  (680, 68886, 2, null, null, 5000, 'server_choice'),
  (680, 68886, 3, 21841, null, null, 'server_choice'),
  (680, 68886, 4, null, 48672, null, 'server_choice'),
  (680, 68886, 5, null, 48529, null, 'server_choice'),
  (680, 68886, 6, null, 49299, null, 'server_choice');

-- He stops at the nodes of 21842 whose eventId is 1, 2 and 3. The 90 s are bezgelor's.
insert into content.dungeon_walk_ambush
  (event_id, creature_id, position, node_event_id, ambusher_ids, at_most_ms, at_most_source, source)
values
  (680, 68860, 1, 1, '{69062}', 90000, 'bezgelor_guess', 'server_choice'),
  (680, 68860, 1, 2, '{69063}', 90000, 'bezgelor_guess', 'server_choice'),
  (680, 68860, 1, 3, '{69064,69065}', 90000, 'bezgelor_guess', 'server_choice');

-- The friendly Skeech (Creature2 67991) stands for the event though no goal names it.
insert into content.dungeon_window
  (event_id, creature_id, from_goal_id, until_goal_id, source)
values
  (680, 67961, null, 4655, 'server_choice'),
  (680, 68854, 4642, null, 'server_choice'),
  (680, 68860, 4447, 4642, 'server_choice'),
  (680, 68886, 4655, 4447, 'server_choice');
