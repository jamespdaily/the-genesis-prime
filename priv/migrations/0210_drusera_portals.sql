-- The portals of Drusera's ten story quests: where each one lands, the way back and what
-- counts the quests' last goals.
--
-- A portal (InstancePortal type 1, no activate spell) is a row of `zone_exit`: its press
-- takes the player to the story world of its quest. Each pair of sides shares a landing. The
-- landings of Worlds 2173, 2189, 2352 and 2988 are the client's exit markers
-- (WorldZone.worldLocation2IdExit). World 2967's zones name none, so its landing is this
-- server's choice, at the circle the client points the quest's last goal at (QuestDirection
-- 2317). The portals stand by the place file `drusera_portals`.
insert into content.zone_exit (creature_id, world_location2_id, objective_id, source)
values
  (50377, 38712, null, 'client'),
  (50402, 38712, null, 'client'),
  (50431, 38927, null, 'client'),
  (50439, 38927, null, 'client'),
  (50853, 39878, null, 'client'),
  (50854, 39878, null, 'client'),
  (56259, 48762, null, 'server_choice'),
  (56258, 48762, null, 'server_choice'),
  (56261, 42563, null, 'client'),
  (56260, 42563, null, 'client');

-- The way back: a step off a landing and on again returns the player to the capital's portal
-- marker of their own side. A pad may now carry one player faction alone, so a landing
-- has a row for each side; a row with no faction still carries every player.
alter table content.teleporter_pad
  add column faction_id integer,
  drop constraint teleporter_pad_pkey,
  add constraint teleporter_pad_from_and_side_are_unique
    unique nulls not distinct (from_world_location2_id, faction_id),
  add constraint teleporter_pad_faction_is_a_players check (faction_id in (166, 167));
comment on column content.teleporter_pad.faction_id is 'The Faction2 of the one player side the pad carries, or null for both.';

insert into content.teleporter_pad (from_world_location2_id, to_world_location2_id, faction_id, source)
values
  (38712, 40023, 167, 'server_choice'),
  (38712, 40027, 166, 'server_choice'),
  (38927, 40023, 167, 'server_choice'),
  (38927, 40027, 166, 'server_choice'),
  (39878, 40023, 167, 'server_choice'),
  (39878, 40027, 166, 'server_choice'),
  (48762, 40023, 167, 'server_choice'),
  (48762, 40027, 166, 'server_choice'),
  (42563, 40023, 167, 'server_choice'),
  (42563, 40027, 166, 'server_choice');

-- A temporary guess: the story of the five worlds is not played, so the arrival stands in for
-- it, for ten last goals. These two, of quests 8872 and 8873, count at the landing's stored
-- place, as those quests have no zone goal; each of the other eight counts once its quest's
-- zone goal is met, by the rule for unmarked goals.
insert into content.place_goal_marker (objective_id, world_location2_id, source)
values
  (15945, 38927, 'server_choice'),
  (15942, 38927, 'server_choice');
