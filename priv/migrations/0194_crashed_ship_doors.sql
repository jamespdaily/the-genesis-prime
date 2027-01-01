-- The yes at a console of the two crashed ships of Western Grimvault (Creature2 38466 and 38467,
-- the Fist of Azrion; 46791 and 46792, the Widowmaker) takes the player into the ship and back
-- to its door. The client's rows ask the question (ClientSideInteraction 929, 930, 941 and 942)
-- and name no landing: the four pairs of console and landing are bezgelor's. No row names an
-- objective: the goals of entering a ship (QuestObjective 14321 and 14618) count the use of
-- the console itself.
insert into content.zone_exit (creature_id, world_location2_id, objective_id, source)
values
  (38466, 30459, null, 'bezgelor'),
  (38467, 32779, null, 'bezgelor'),
  (46791, 32610, null, 'bezgelor'),
  (46792, 38258, null, 'bezgelor');
