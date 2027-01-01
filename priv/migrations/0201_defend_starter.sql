-- The starter of the Defend event of quest 6421 (PathSoldierEvent 254), which no other
-- content holds: the Injured Collegium Researcher 28632, a `client` stand at its goal's
-- marker (WorldLocation2 22094), with the marker's facing. Faction, display and outfit are
-- the client's rows, the display and the outfit the first of their groups.
insert into content.spawn (
  source, entity_type, creature_id, world_id, area_id, x, y, z,
  rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id,
  faction_id, base_faction_id, active_prop_id, world_socket_id,
  page_url, captured, facing_guess
) values
  (
    'client', 0, 28632, 22, 43, -1769.943, -955.537, -1277.368,
    0, 0, 0, 30331, 9058, 219, 219, 0, 0,
    null, null, false
  );
