-- Content table `teleporter_pad`: a teleporter pad of the client's map and where a step onto
-- it takes the player, both as WorldLocation2 rows, loaded once at start
-- (genesis_prime/root/content/cave_entrance). The load checks both rows against the client's
-- table and that they are of one world (genesis_prime/unit/movement/pad).
--
-- The pod under the Bio-Mech Facility (33429) lies on a prop of the map, so no spawn stands
-- there and the row is keyed by marker. The client pairs the pod with no landing: its pair
-- with the arrival place of Phagelab Level 1 (33464, WorldZone 2336's
-- `worldLocation2IdExit`), and the way back, are guesses of the server.
create table content.teleporter_pad (
  from_world_location2_id integer not null,
  to_world_location2_id integer not null,
  source text not null,
  constraint teleporter_pad_pkey primary key (from_world_location2_id),
  constraint teleporter_pad_source_is_a_content_source
    foreign key (source) references content.content_source (name),
  constraint teleporter_pad_from_is_positive check (from_world_location2_id > 0),
  constraint teleporter_pad_to_is_positive check (to_world_location2_id > 0)
);
comment on table content.teleporter_pad is 'A teleporter pad of the client''s map and where it leads.';
comment on column content.teleporter_pad.from_world_location2_id is 'The WorldLocation2 row of the pad a player steps on.';
comment on column content.teleporter_pad.to_world_location2_id is 'The WorldLocation2 row the player arrives at.';

insert into content.teleporter_pad (from_world_location2_id, to_world_location2_id, source)
values
  (33429, 33464, 'server_choice'),
  (33464, 33429, 'server_choice');
