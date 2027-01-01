-- Ellevar's Soldier events (World 22): the holdouts of quests 6589 (PathSoldierEvent 285),
-- 6606 (289), 6890 (313) and 6911 (312), and the Defend event of quest 6648 (293). An event
-- starts at the press of its starter: Creature2 30662 and 32913 stand from the world data,
-- 30248 and 32551 from a migration, at their goals' markers, and 35857, the Rescue Flare of
-- 6648, from the world data. The client's rows give an event's times and wave indexes; these
-- rows give the starter, the pause after a dead wave, who attacks in each wave and which
-- units a Defend event defends.
--
-- 6589 (`bezgelor`): the creatures, the 7 s pause and the three points are bezgelor
-- 35b068943's record of a retail recording; the points are WorldLocation2 23424 (left),
-- 23425 (right) and 23426 (middle). Which attacker comes from which point is bezgelor's
-- guess.
--
-- 6606 (`bezgelor`): the creatures and the 5 s pause are from a recording. The points, 33 to
-- 47 m from the starter, are bezgelor's guess. Heights are the floor the client's files give
-- at the point (`scripts/data/dungeon_scan.py floors`).
--
-- 6890 and 6911 (`server_choice`): the creatures are the ones whose Creature2 description
-- names the quest or its holdout. The wave split, the 5 s pause and the points, 3 m from
-- the starter, are guesses. 32913's holodisplay stands 2.8 m over the only floor there. A
-- guess that a player would find harder than every recorded event has its weakest attackers
-- left out: two 34387 of 6890 and one 32903 of 6911.
--
-- 6648 (`bezgelor`): the creatures, the 3 s pause, the points, the waves, and the four
-- defended units with where each stands and the share of its health it starts with, are
-- bezgelor 35b068943's record of a retail recording (Ghost Ravenstorm, 2018). Each attacker
-- goes for its own unit (`each_defended`): a wave's first attacker for the first unit. The
-- attackers of a wave are in the order of x, then z.
--
-- A level is the quest's, kept inside the creature's Creature2 range (a guess).
--
-- Gap: the client's faction of the Tunnelweb of the holdout of Ellevar's quest 6606 and of the Webwood of that of quest 6890 is Neutral to the Dominion, and that they attack first is a guess of this server
-- Gap: which point each attacker of the holdouts of Ellevar's quests 6589 and 6606 comes from is a guess
-- Gap: in the holdout of Ellevar's quest 6606 one Tunnelweb Weaver came about 2 s after the other three, and the delay is dropped
-- Gap: the Provisions that start the holdout of Ellevar's quest 6606 stay when they are used, so that a lost event can be pressed again, where the game's own vanish
-- Gap: the ring on the ground (Creature2 16585), the cutscene of quest 6589, the priest, the Witchdoctor and all spoken lines of Ellevar's holdouts are not played
-- Gap: the waves, their points and the pause of the holdouts of Ellevar's quests 6890 and 6911 are guesses of this server
-- Gap: the levels of the attackers of Ellevar's holdouts (quests 6589, 6606, 6890 and 6911) are guesses of this server, taken from the quest's level
-- Gap: the units of the Defend event of Ellevar's quest 6648 stand at their places from the press, where in the game they ran in from the north-east over 7 to 9 s, knelt, cried out and ran off after a win
-- Gap: in the Defend event of Ellevar's quest 6648 three attackers open with a cone (Spell4 34564 and 34565) and the starter's flare gives the player a healing effect (Spell4 33794): neither is played, and an attacker uses its own stored attack at its own pace
-- Gap: which unit each attacker of the Defend event of Ellevar's quest 6648 goes for first is a guess, and so is that every attacker goes for the first unit that lives when it chooses again
-- Gap: the ring on the ground (Creature2 16585) and the spoken lines of the Defend event of Ellevar's quest 6648 are not played
-- Gap: the levels of the creatures of the Defend event of Ellevar's quest 6648 are guesses of this server, taken from the quest's level

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, source)
values
  (285, 30248, 7000, 'bezgelor'),
  (289, 30662, 5000, 'bezgelor'),
  (313, 32551, 5000, 'server_choice'),
  (312, 32913, 5000, 'server_choice');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (285, 0, 30534, 7, 22, 393, -2933.01, -817.4, -3643.38, false, 'bezgelor'),
  (285, 0, 30534, 7, 22, 393, -2927.15, -817.92, -3650.92, false, 'bezgelor'),
  (285, 1, 30534, 7, 22, 393, -2933.01, -817.4, -3643.38, false, 'bezgelor'),
  (285, 1, 30533, 7, 22, 393, -2932.9, -817.71, -3649.64, false, 'bezgelor'),
  (285, 2, 30535, 7, 22, 393, -2927.15, -817.92, -3650.92, false, 'bezgelor'),
  (285, 2, 30533, 7, 22, 393, -2932.9, -817.71, -3649.64, false, 'bezgelor'),
  (285, 3, 30534, 7, 22, 393, -2933.01, -817.4, -3643.38, false, 'bezgelor'),
  (285, 3, 30535, 7, 22, 393, -2927.15, -817.92, -3650.92, false, 'bezgelor'),
  (285, 3, 30533, 7, 22, 393, -2932.9, -817.71, -3649.64, false, 'bezgelor'),
  (289, 0, 31025, 6, 22, 388, -2655.5, -748.62, -4020.5, false, 'bezgelor'),
  (289, 0, 31025, 6, 22, 388, -2653.3, -748.75, -4022.6, false, 'bezgelor'),
  (289, 0, 31025, 6, 22, 388, -2651.2, -748.75, -4024.7, false, 'bezgelor'),
  (289, 0, 31025, 6, 22, 388, -2661.8, -744.72, -4031.1, false, 'bezgelor'),
  (289, 1, 31025, 6, 22, 388, -2661.1, -755.21, -3978.8, false, 'bezgelor'),
  (289, 1, 31024, 6, 22, 388, -2662.4, -754.7, -3981.5, false, 'bezgelor'),
  (289, 1, 31023, 6, 22, 388, -2663.8, -754.31, -3984.2, false, 'bezgelor'),
  (289, 2, 45878, 6, 22, 388, -2601.2, -754.34, -3980.4, true, 'bezgelor'),
  (313, 0, 34387, 9, 22, 410, -2749.3, -730.65, -2727.6, false, 'server_choice'),
  (313, 1, 34386, 9, 22, 410, -2749.3, -730.65, -2727.6, false, 'server_choice'),
  (313, 1, 34386, 9, 22, 410, -2755.3, -731.31, -2727.6, false, 'server_choice'),
  (313, 2, 34385, 9, 22, 410, -2749.3, -730.65, -2727.6, false, 'server_choice'),
  (312, 0, 32903, 10, 22, 410, -3094.0, -889.86, -3152.1, false, 'server_choice'),
  (312, 1, 32903, 10, 22, 410, -3097.0, -889.86, -3149.1, false, 'server_choice'),
  (312, 1, 32902, 10, 22, 410, -3097.0, -889.86, -3155.1, false, 'server_choice'),
  (312, 2, 32902, 10, 22, 410, -3094.0, -889.86, -3152.1, false, 'server_choice'),
  (312, 2, 32902, 10, 22, 410, -3100.0, -889.86, -3152.1, false, 'server_choice'),
  (312, 3, 32904, 10, 22, 410, -3097.0, -889.86, -3149.1, false, 'server_choice');

insert into content.soldier_event (event_id, starter_creature_id, pause_ms, attacks, source)
values
  (293, 35857, 3000, 'each_defended', 'bezgelor');

insert into content.soldier_event_defended (event_id, position, creature_id, level, world_id, world_zone_id, x, y, z, health_share, source)
values
  (293, 1, 35862, 12, 22, 1638, -2189.31, -734.35, -3236.24, 0.71, 'bezgelor'),
  (293, 2, 35859, 12, 22, 1638, -2196.57, -735.41, -3231.93, 0.76, 'bezgelor'),
  (293, 3, 35861, 12, 22, 1638, -2190.63, -735.37, -3224.06, 0.77, 'bezgelor'),
  (293, 4, 35860, 12, 22, 1638, -2184.85, -734.22, -3228.2, 0.71, 'bezgelor');

insert into content.soldier_event_attacker (event_id, wave_index, creature_id, level, world_id, world_zone_id, x, y, z, boss, source)
values
  (293, 0, 31690, 12, 22, 1638, -2176.0, -736.3, -3259.6, false, 'bezgelor'),
  (293, 0, 31690, 12, 22, 1638, -2158.11, -733.7, -3228.8, false, 'bezgelor'),
  (293, 1, 31690, 12, 22, 1634, -2153.6, -735.2, -3259.8, false, 'bezgelor'),
  (293, 1, 31690, 12, 22, 1634, -2148.3, -733.2, -3239.3, false, 'bezgelor'),
  (293, 2, 31690, 12, 22, 1638, -2176.0, -736.3, -3259.6, false, 'bezgelor'),
  (293, 2, 31691, 12, 22, 1634, -2148.3, -733.2, -3239.3, false, 'bezgelor'),
  (293, 3, 31691, 12, 22, 1638, -2176.0, -736.3, -3259.6, false, 'bezgelor'),
  (293, 3, 31690, 12, 22, 1634, -2148.3, -733.2, -3239.3, false, 'bezgelor'),
  (293, 4, 31930, 12, 22, 1634, -2148.3, -733.2, -3239.3, false, 'bezgelor');
