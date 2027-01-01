-- The way into Exo-Lab XC42 (World 1833) from Flamedancer Enclave in Malgrave, the way back,
-- and the places that count the two goals of "The Cult of the Cube" that name none.
--
-- In: the Unstable Ground (Creature2 36236) casts Spell4 64956, which the client offers only
-- with quest 7375 or 8551 accepted or done (Prerequisite 16933). It asks no question and
-- counts no goal. The landing is 29589, the exit marker of WorldZone 1978, Exo-Lab XC42:
-- that the press leads there is this server's choice.
insert into content.zone_exit (creature_id, world_location2_id, objective_id, source)
values (36236, 29589, null, 'server_choice');

-- Out: a step onto the landing leads back to the Enclave, to 32715, which QuestDirection 408
-- names beside the Unstable Ground. The client names no way out, and nothing leads back in
-- but another press: both are the server's choice.
insert into content.teleporter_pad (from_world_location2_id, to_world_location2_id, source)
values (29589, 32715, 'server_choice');

-- "Locate Artemis Zin" (13896, 13669) is reached at 29595, the circle of the centre hall
-- (WorldZone 4238), and "Catch up to her" (13897, 13898) at 29596, the circle of the north
-- room (WorldZone 4239). The goals name no marker: which circle counts which is the
-- server's choice.
insert into content.place_goal_marker (objective_id, world_location2_id, source)
values
  (13896, 29595, 'server_choice'),
  (13669, 29595, 'server_choice'),
  (13897, 29596, 'server_choice'),
  (13898, 29596, 'server_choice');
