-- Two rows more of `tool_objective`: the goals that ask the player to summon an extractor robot,
-- each done by a press of a tracker button (0x176), a choice of the server (`server_choice`).
--
--   objective  quest (slot)  Spell4  what ties the two
--   9215       5887 (0)      31895   the description names quests 5887 and 5888
--   9219       5888 (0)      31895   the same
--
-- Each goal is type 5, count 4, with no reward pane, and the spell is cast on the caster, so one
-- finished cast counts one. The link is made by genesis_prime/shared/quest/tool_link and each row
-- is checked at the load (genesis_prime/character/quest/tool_objective).

insert into tool_objective (objective_id, source) values
  (9215, 'server_choice'),
  (9219, 'server_choice');
