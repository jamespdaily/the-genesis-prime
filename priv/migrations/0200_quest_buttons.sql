-- Five rows more of `tool_objective`: four type 5 goals a spell advances and one type 14 checklist,
-- each done by a press of a tracker button (0x176), a choice of the server (`server_choice`).
--
--   objective  quest (slot)  Spell4  what ties the two
--   13544      7402 (0)      39619   Spell4Effects 166903 advances quest 7402 slot 0
--   14488      8000 (0)      41780   Spell4Effects 93960 advances quest 8000 slot 0
--   13480      6650 (2)      39690   Spell4Effects 87410 advances quest 6650 slot 2
--   8753       5825 (0)      31748   Spell4Effects 59362 advances quest 5825 slot 0
--   13987      7782 (1)      41170   the description names quest 7782 and the cast group 4906
--                                    is the checklist's own group, Creature2 39082 alone
--
-- No client table gives the player any of these spells: that the server offers each as a button
-- is read from the spell's name and rows. The link is made by genesis_prime/shared/quest/tool_link
-- and each row is checked at the load (genesis_prime/character/quest/tool_objective).

insert into tool_objective (objective_id, source) values
  (8753, 'server_choice'),
  (13480, 'server_choice'),
  (13544, 'server_choice'),
  (13987, 'server_choice'),
  (14488, 'server_choice');
