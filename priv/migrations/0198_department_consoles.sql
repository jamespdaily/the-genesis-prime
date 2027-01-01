-- The consoles of the Departments of Grimvault's two crashed ships: the yes at an entry
-- console takes the player into Department YYZ (Creature2 38482) or 5150 (46796), and the
-- yes at an exit console (38481, 46797) back to its ship's Sick Bay
-- (genesis_prime/shared/player/zone_exit). Each console's spell asks yes or no
-- (ClientSideInteraction 931, 932, 943, 944, interactionType 4).
--
-- The rows are bezgelor's: the client's rows name no landing, so which console lands at
-- which WorldLocation2 marker is not the client's. 46796's row names goal 14634 "Find
-- Department 5150", whose reward pane (TargetGroup 7681) lists the console: a place goal
-- with no marker, which the yes counts.
insert into content.zone_exit (creature_id, world_location2_id, objective_id, source)
values
  (38482, 30492, null, 'bezgelor'),
  (38481, 30497, null, 'bezgelor'),
  (46796, 38045, 14634, 'bezgelor'),
  (46797, 38044, null, 'bezgelor');
