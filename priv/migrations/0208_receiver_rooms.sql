-- The doors of the rooms where the ten quests of Drusera are handed in, rows of `zone_exit`:
-- the yes at a lever of Thayd takes an Exile to the Secret Ops Center (62142) and back
-- (62159); the yes at Illium's door takes a Dominion player to the reception (62188), at the
-- reception's panel into the Enigma Chamber (62186), and at the chamber's panel (62187) and
-- the reception's door (62189) the way back. Each door's spell asks yes or no
-- (ClientSideInteraction 1091 to 1096, interactionType 4), and no row names an objective
-- (genesis_prime/shared/player/zone_exit). The four stands the world database lacks are in
-- the place file `receiver_rooms`.
--
-- The rows are bezgelor's (3211739ae, objective_teleports.json): the client's rows name no
-- landing, so which door lands at which WorldLocation2 marker is not the client's. The
-- exit markers 45974, 45975 and 45985 of the zones are left out: bezgelor finds them behind
-- or inside the doors.
insert into content.zone_exit (creature_id, world_location2_id, objective_id, source)
values
  (62142, 46297, null, 'bezgelor'),
  (62159, 46290, null, 'bezgelor'),
  (62188, 45956, null, 'bezgelor'),
  (62186, 46291, null, 'bezgelor'),
  (62187, 46040, null, 'bezgelor'),
  (62189, 45976, null, 'bezgelor');
