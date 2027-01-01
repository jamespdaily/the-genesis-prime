-- Wilderrun's Soldier holdout (World 22): quest 7763, The Hybrid Synthesis (PathSoldierEvent
-- 589). It starts at the press of the Hybridization Console (Creature2 39072), which stands
-- from the world data at its goal's marker (WorldLocation2 31048, WorldZone 2183). The client's
-- rows give the event's times and wave indexes; these rows give the starter, the pause after a
-- dead wave and who attacks in each wave.
--
-- The attackers are the three creatures the client's rows describe as `Q7763 Holdout`, each of
-- level 41: the Failed Luminai Prototypes 58984 (a skeleton) and 58985 (a human), and the
-- Luminai Prototype 58986, which comes last. No recording shows the event. How many come, in
-- which wave, the 5 s pause and the points are guesses (`server_choice`). The points lie 10
-- from the console, inside the area where the retail record saw the prototypes. Heights are
-- the floor the client's files give at the point (`scripts/data/dungeon_scan.py floors`).
--
-- Gap: the counts, the order, the points and the pause of the holdout of Wilderrun's quest 7763 are guesses of this server
-- Gap: the ring on the ground (Creature2 16585) and the spoken lines of the holdout of Wilderrun's quest 7763 are not played

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, source)
values
  (589, 39072, 5000, 'server_choice');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (589, 0, 58984, 41, 22, 2183, 1632.7, -995.62, -3912.7, false, 'server_choice'),
  (589, 0, 58984, 41, 22, 2183, 1646.7, -995.62, -3912.7, false, 'server_choice'),
  (589, 0, 58985, 41, 22, 2183, 1639.7, -995.6, -3909.7, false, 'server_choice'),
  (589, 1, 58984, 41, 22, 2183, 1630.0, -995.5, -3919.7, false, 'server_choice'),
  (589, 1, 58984, 41, 22, 2183, 1649.5, -995.54, -3919.7, false, 'server_choice'),
  (589, 1, 58985, 41, 22, 2183, 1632.7, -995.62, -3912.7, false, 'server_choice'),
  (589, 1, 58985, 41, 22, 2183, 1646.7, -995.62, -3912.7, false, 'server_choice'),
  (589, 2, 58986, 41, 22, 2183, 1639.7, -995.6, -3909.7, true, 'server_choice');
