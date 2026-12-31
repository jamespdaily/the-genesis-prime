-- The capital ships, rows of `zone_exit`: the objects of Thayd, Illium, Wilderrun and
-- Malgrave that ask the player yes or no and take it to the zone the ship names. No row
-- names an objective: the quests that ask for that zone count the player's arrival.
--
-- The client's rows name the question and no place the yes leads to, so each landing is a
-- WorldLocation2 row picked for the ship, with its source:
-- - `client`: the target of the client's own spell of the same trip. 37803 is also the marker
--   of quest 8800's arrival (Spell4 45066, ship 67490); 32543 (Spell4 42153, ship 67494),
--   36742 (Spell4 44076, ship 67487) and 36743 (Spell4 42161, ship 67492).
-- - `server_choice`: the target of a client teleport spell that leads to the same zone, not
--   made for the ship: 36729 (Spell4 44079, ships 47606 and 51204, to Illium), 36732 (Spell4
--   44078, ships 47605 and 51208, to Thayd), 21660 (Spell4 59265, ship 47505) and 21659
--   (Spell4 59263, ship 47459), both into Wilderrun, and 44999 (Spell4 74836, ship 67488) and
--   44957 (Spell4 74835, ship 67493), both into Grimvault.
-- - `bezgelor`: 40705 (ship 51202) and 40707 (ship 51207) in Malgrave, each a few metres
--   from the ship that leads back.
-- - `bezgelor_guess`: 53011 (ship 67491) and 53009 (ship 67480) in Crimson Badlands.

insert into content.zone_exit (creature_id, world_location2_id, objective_id, source)
values
  (67491, 53011, null, 'bezgelor_guess'),
  (67480, 53009, null, 'bezgelor_guess'),
  (47606, 36729, null, 'server_choice'),
  (51202, 40705, null, 'bezgelor'),
  (47605, 36732, null, 'server_choice'),
  (51207, 40707, null, 'bezgelor'),
  (47505, 21660, null, 'server_choice'),
  (47459, 21659, null, 'server_choice'),
  (67490, 37803, null, 'client'),
  (51204, 36729, null, 'server_choice'),
  (51208, 36732, null, 'server_choice'),
  (67494, 32543, null, 'client'),
  (67487, 36742, null, 'client'),
  (67492, 36743, null, 'client'),
  (67488, 44999, null, 'server_choice'),
  (67493, 44957, null, 'server_choice');
