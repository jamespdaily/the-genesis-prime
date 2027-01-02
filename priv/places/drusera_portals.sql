-- The portals of Drusera's ten story quests, in Thayd and Illium, and the exit teleporters of
-- the story Worlds 2352 and 2967. A press of a portal is a row of `content.zone_exit`, and a
-- step off its landing and on again is a row of `content.teleporter_pad`.
--
-- Written by hand: the world database has none of the eleven creatures.
-- compared with spawn.tsv e343e8f9966072cf0147fe738cb19e2ebc9987440e9f8325babda3133ddef002
--
-- Each side's portals stand at one marker of the client's map, the marker of each quest's
-- first goal: the Exiles' at WorldLocation2 40023 in Thayd (World 51, WorldZone 2957), the
-- Dominion's at 40027 in Illium (World 22, WorldZone 2191). A portal shows only to a player
-- who holds its quest (`Creature2.prerequisiteIdVisibility`). The client's map has a floor
-- at each marker's height. Each display is an entry of the creature's display group.
--
-- The exit teleporters (Creature2 48308, "W2173 - Instance Exit Teleporter") stand at the
-- landings 39878 and 48762, where the client's map draws no pod. Nothing is pressed on them:
-- the pad at the landing is what takes the player back.
--
-- Gap: the five story worlds of Drusera's quests are empty: Drusera does not stand there and no story is played, and the arrival stands in for it, for ten goals
-- Gap: all players of both sides share each story world of Drusera's quests
-- Gap: the goal Enter the Portal of quests 8872 and 8873 counts beside the portal, by the client's own marker
-- Gap: the landing in World 2967 is this server's choice, at the client's circle for the quest's last goal
-- Gap: the pods as the way out of Drusera's story worlds, the return to the capital's portal marker and the exit teleporters in Worlds 2352 and 2967 are guesses
-- Gap: the way each portal and exit teleporter of Drusera's quests faces is a guess
-- Gap: the last goal of Drusera's quests counts when the client says its world is loaded, not at the placement itself
-- Gap: the route bot can plan a way through Drusera's portals, but no leg of its route plays in a capital, so no run has gone through one

insert into content.spawn (
  source, entity_type, creature_id, world_id, area_id, x, y, z,
  rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id,
  faction_id, base_faction_id, active_prop_id, world_socket_id,
  page_url, captured, facing_guess
) values
  (
    'client', 14, 50377, 51, 2957, 3955.727, -817.664, -2663.232,
    0, 0, 0, 29666, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'client', 14, 50402, 22, 2191, -3679.949, -851.298, -1049.352,
    0, 0, 0, 29666, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'client', 14, 50431, 51, 2957, 3955.727, -817.664, -2663.232,
    0, 0, 0, 29666, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'client', 14, 50439, 22, 2191, -3679.949, -851.298, -1049.352,
    0, 0, 0, 29666, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'client', 14, 50853, 51, 2957, 3955.727, -817.664, -2663.232,
    0, 0, 0, 29742, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'client', 14, 50854, 22, 2191, -3679.949, -851.298, -1049.352,
    0, 0, 0, 29742, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'client', 14, 56259, 51, 2957, 3955.727, -817.664, -2663.232,
    0, 0, 0, 29834, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'client', 14, 56258, 22, 2191, -3679.949, -851.298, -1049.352,
    0, 0, 0, 29834, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'client', 14, 56261, 51, 2957, 3955.727, -817.664, -2663.232,
    0, 0, 0, 29834, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'client', 14, 56260, 22, 2191, -3679.949, -851.298, -1049.352,
    0, 0, 0, 29834, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'client', 10, 48308, 2352, 2763, -26.061, 14.372, 44.614,
    0, 0, 0, 26221, 0, 219, 219, 0, 0,
    null, null, false
  ),
  (
    'client', 10, 48308, 2967, 2899, -101.41, -872.25, 231.031,
    0, 0, 0, 26221, 0, 219, 219, 0, 0,
    null, null, false
  );
