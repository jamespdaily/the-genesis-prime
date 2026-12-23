-- The place a player left for a plot of the Skyplot, and the exit pad that takes it back.
--
-- The eight columns are the place as the character's own place is: World row,
-- zone, position and facing. A place save writes them in the statement that
-- writes the place (save_place.sql), so a character holds both as one save left
-- them. All eight are NULL for a character that has never left for a plot.
alter table character
  add column return_world_id integer
    constraint character_return_world_fits_the_entry
      check (return_world_id between 0 and 32767),
  add column return_world_zone_id integer
    constraint character_return_zone_fits_the_entry
      check (return_world_zone_id between 0 and 32767),
  add column return_position_x real,
  add column return_position_y real,
  add column return_position_z real,
  add column return_rotation_yaw real,
  add column return_rotation_pitch real,
  add column return_rotation_roll real,
  add constraint character_return_place_is_whole
    check (
      num_nulls(
        return_world_id, return_world_zone_id,
        return_position_x, return_position_y, return_position_z,
        return_rotation_yaw, return_rotation_pitch, return_rotation_roll
      ) in (0, 8)
    ),
  add constraint character_return_place_is_finite
    check (
      return_position_x between -3.4028235e38 and 3.4028235e38
      and return_position_y between -3.4028235e38 and 3.4028235e38
      and return_position_z between -3.4028235e38 and 3.4028235e38
      and return_rotation_yaw between -3.4028235e38 and 3.4028235e38
      and return_rotation_pitch between -3.4028235e38 and 3.4028235e38
      and return_rotation_roll between -3.4028235e38 and 3.4028235e38
    );

-- The exit pad of a plot, "Generic Micro Exit Teleporter" (Creature2 6153), in
-- World 1229, the Skyplot, where the world database holds no spawn. Its place
-- is WorldLocation2 20537, facing as that row's quaternion turns: bezgelor's
-- choice, taken as a marked guess. Display 21359 is from the client's table: the
-- one entry of the creature's display group (Creature2DisplayGroupEntry, group
-- 23946). Faction 219 is the client's too (Creature2.factionId).
insert into spawn (
  source, entity_type, creature_id, world_id, area_id, x, y, z,
  rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id,
  faction_id, base_faction_id, active_prop_id, world_socket_id
) values (
  'server_choice', 10, 6153, 1229, 1136,
  1567.4266357421875, -707.1685180664062, 1323.069091796875,
  2.7547693, 0, 0, 21359, 0, 219, 219, 0, 0
);
