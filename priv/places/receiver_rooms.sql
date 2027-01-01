-- The stands of the rooms under the capitals where the ten quests of Drusera are handed in:
-- the Dominion's receiver, Takigurian (Creature2 61415), and the three doors of the rooms
-- under Illium that the world database lacks (62186, 62187, 62189). The yes at a door is a
-- row of `content.zone_exit`. The Exiles' receiver (61412), their two levers and Illium's
-- door into the reception (62188) are stands of the world database.
--
-- Written by hand: the world database has none of the four, and no stand near theirs.
-- compared with spawn.tsv e343e8f9966072cf0147fe738cb19e2ebc9987440e9f8325babda3133ddef002
--
-- Each door stands on its prop of the client's map (`active_prop_id`), turned as the prop's
-- own door is: half a circle from the prop, as the captured 62188 and 62159 stand on theirs.
-- Their places are the map's and match bezgelor's; the display is the one the model of each
-- prop has in the creature's display group.
--
-- Takigurian stands at WorldLocation2 45954 (WorldZone 4367), where Jabbithole's pages of
-- zones 459 and 78 put the Chancellor, at (-3251, -1827) with the decimals cut. The height is
-- the marker's, and the floor of the client's map lies 0.08 below it. Display 34802, outfit
-- 9057 and faction 170 are the client's rows. No source gives their facing. Half a circle is a
-- guess from the Exiles' receiver (61412): their own marker (45982) has the facing of 45954, and
-- the captured unit is turned half a circle (`facing_guess` marks a retail record's only).
--
-- Gap: the client names no landing for the six doors of the receivers' rooms, so which door leads where is bezgelor's
-- Gap: the way Takigurian faces is a guess from the way the Exiles' receiver stands on a like marker
-- Gap: nobody stands at the receiver circle of quest 10575 (WorldLocation2 53071), since the server stands a receiver once in a world; the quest may be handed in by communicator
-- Gap: without the world database the door into the reception (62188) does not stand, so the Dominion's receiver cannot be reached
-- Gap: the last goal of quests 10096 and 10097, the way through the Alpha Sanctum, counts a second press of the portal about 30 seconds after the first, as the Alpha Sanctum is not played
-- Gap: the teleporters in the receivers' rooms for quests 9501 and 9502 lead nowhere
-- Gap: the route bot presses no door of the receivers' rooms, so its survey stops at their hand-ins

insert into content.spawn (
  source, entity_type, creature_id, world_id, area_id, x, y, z,
  rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id,
  faction_id, base_faction_id, active_prop_id, world_socket_id,
  page_url, captured, facing_guess
) values
  (
    'client', 10, 62186, 22, 4366, -3153.83, -1034.367, -1781.568,
    3.0014, 0, 0, 24059, 0, 219, 219, 11025186787875, 0,
    null, null, false
  ),
  (
    'client', 10, 62187, 22, 4367, -3253.91, -1026.505, -1791.011,
    -0.1402, 0, 0, 24059, 0, 219, 219, 4608505647653, 0,
    null, null, false
  ),
  (
    'client', 10, 62189, 22, 4366, -3156.048, -1037.313, -1760.541,
    -3.1416, 0, 0, 29763, 0, 219, 219, 10801848488483, 0,
    null, null, false
  ),
  (
    'client', 0, 61415, 22, 4367, -3251.606, -1026.71, -1827.412,
    3.1416, 0, 0, 34802, 9057, 170, 170, 0, 0,
    null, null, false
  );
