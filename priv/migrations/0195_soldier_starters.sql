-- The starters of three Soldier holdouts that no other content holds: the Poisoned
-- Spirit-Walker 30248 (quest 6589), the Unfinished Draft 32551 (quest 6890) and Acolyte
-- Maros 23394 (quest 5452). Each is a `client` stand at its goal's marker (WorldLocation2
-- 23356, 25102 and 16876), with the marker's facing. Faction, display and outfit are the
-- client's rows, the display and the outfit the first of their groups.
insert into content.spawn (
  source, entity_type, creature_id, world_id, area_id, x, y, z,
  rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id,
  faction_id, base_faction_id, active_prop_id, world_socket_id,
  page_url, captured, facing_guess
) values
  (
    'client', 10, 30248, 22, 393, -2948.071, -818.96, -3661.337,
    -0.222858, 0, 0, 22436, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'client', 10, 32551, 22, 410, -2752.301, -730.997, -2727.597,
    0, 0, 0, 27128, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'client', 0, 23394, 51, 1151, 2028.415, -960.217, -761.802,
    -3.105175, 0, 0, 26356, 9017, 508, 508, 0, 0,
    null, null, false
  );
