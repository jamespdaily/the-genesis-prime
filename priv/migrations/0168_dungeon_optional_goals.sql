-- The optional goals of the four open dungeons that stored creatures finish, and the limits of
-- their medals.
--
-- Each goal stands beside the steps: it has no step, and no step waits for it. A goal of kind
-- `counted` counts the deaths of the creatures its row's TargetGroup lists (`client`). The
-- TargetGroups of 501, 502, 503, 630 and 641 are of sets, which the server matches no unit
-- against, so those goals name bezgelor's creatures (`bezgelor`). Their type,
-- KillClusterTargetGroup, counts groups by its name; here each creature killed counts one.
--
-- When each opens (`source`):
--   - 453 (Darkwitch Gurka) once Grond's goal (444) has succeeded, as a community tester of
--     the original game reports (`bezgelor`).
--   - 556 (Arcanist Breeze-Binder) with the event, a guess.
--   - The others with the event, as bezgelor has them.
insert into content.dungeon_goal
  (objective_id, event_id, position, kind, creature_ids, creature_source, opens_after_id, source)
values
  (453, 161, 1, 'counted', '{}', null, 444, 'bezgelor'),
  (556, 145, 1, 'counted', '{}', null, null, 'server_choice'),
  (493, 166, 1, 'counted', '{}', null, null, 'bezgelor'),
  (494, 166, 2, 'counted', '{}', null, null, 'bezgelor'),
  (500, 166, 3, 'counted', '{}', null, null, 'bezgelor'),
  (1366, 166, 4, 'counted', '{}', null, null, 'bezgelor'),
  (495, 166, 5, 'counted', '{}', null, null, 'bezgelor'),
  (501, 166, 6, 'named', '{28665,28780,28795}', 'bezgelor', null, 'bezgelor'),
  (502, 166, 7, 'named', '{28878,28929,41203}', 'bezgelor', null, 'bezgelor'),
  (503, 166, 8, 'named', '{29248,29251}', 'bezgelor', null, 'bezgelor'),
  (630, 166, 9, 'named', '{28801}', 'bezgelor', null, 'bezgelor'),
  (641, 166, 10, 'named', '{30208}', 'bezgelor', null, 'bezgelor'),
  (321, 148, 1, 'counted', '{}', null, null, 'bezgelor'),
  (440, 148, 2, 'counted', '{}', null, null, 'bezgelor'),
  (334, 148, 3, 'counted', '{}', null, null, 'bezgelor');

-- The server's choice: Bronze is the steps' goals and every optional goal that runs, Silver
-- adds the time bonus and Gold the challenges. While no challenge runs, Gold is every point and
-- Silver is Gold less the cheapest optional goal that pays.
update content.dungeon_event
set medal_bronze = limits.bronze, medal_silver = limits.silver, medal_gold = limits.gold,
  medal_source = 'server_choice'
from (values
  (161, 2000, 4000, 4500),
  (145, 2000, 4000, 4500),
  (166, 5000, 6900, 7200),
  (148, 2800, 5000, 5300)
) as limits (event_id, bronze, silver, gold)
where content.dungeon_event.event_id = limits.event_id;
