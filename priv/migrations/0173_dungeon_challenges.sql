-- The eight challenge goals of the four open dungeons that run, and the medals' limits with
-- them: Gold is Silver and the challenges.
--
-- A goal of kind `unhit` is won when the goal it opens with or after succeeds, and lost to a
-- blow of one of its `spell_ids` on a player. The four spells are the ones the client's goal
-- texts name (`client`). A goal may open once a player stands near a place, a
-- WorldLocation2 row or a ground point of its own, within `opens_near_radius`. A goal's time
-- is its client row's `failureTimeMs` and is stored nowhere.
--
-- 846 opens within 20 of where a community tester of the original game saw it open, as
-- another server records the place (`bezgelor`). 1504 opens within 125 of WorldLocation2
-- 32477, which its own row names: the circle holds the whole of Skash's arena, whose walls
-- stand up to 123 from the place, so he cannot die before the goal opens. That the goal opens
-- there, and when 841, 942, 2382 and 2385 open, is the server's choice.

alter table content.dungeon_goal
  add column spell_ids integer[] not null default '{}',
  add column spell_source text,
  add column opens_near_radius double precision,
  add column opens_near_location_id integer,
  add column opens_near_x double precision,
  add column opens_near_z double precision,
  add column opens_near_source text,
  drop constraint dungeon_goal_kind_is_known,
  drop constraint dungeon_goal_only_a_bonus_waits_for_one_goal,
  add constraint dungeon_goal_kind_is_known check (
    kind in ('counted', 'named', 'used', 'used_of', 'arrived', 'walked', 'unhit')),
  add constraint dungeon_goal_only_a_bonus_waits_for_one_goal check (
    num_nonnulls(step, opens_with_id, opens_after_id, opens_near_radius) <= 1),
  add constraint dungeon_goal_only_an_unhit_goal_has_spells check (
    (kind = 'unhit') = (cardinality(spell_ids) > 0)),
  add constraint dungeon_goal_an_unhit_goal_has_one_opener check (
    kind <> 'unhit' or num_nonnulls(opens_with_id, opens_after_id) = 1),
  add constraint dungeon_goal_spells_are_positive check (0 < all (spell_ids)),
  add constraint dungeon_goal_spells_have_their_source check (
    (cardinality(spell_ids) > 0) = (spell_source is not null)),
  add constraint dungeon_goal_spell_source_is_a_content_source
    foreign key (spell_source) references content.content_source (name),
  add constraint dungeon_goal_a_place_is_whole check (
    (opens_near_x is null) = (opens_near_z is null)
    and num_nonnulls(opens_near_location_id, opens_near_x)
      = num_nonnulls(opens_near_radius)),
  add constraint dungeon_goal_a_place_has_a_size check (
    opens_near_radius > 0 and opens_near_location_id > 0),
  add constraint dungeon_goal_places_have_their_source check (
    (opens_near_radius is null) = (opens_near_source is null)),
  add constraint dungeon_goal_place_source_is_a_content_source
    foreign key (opens_near_source) references content.content_source (name);

insert into content.dungeon_goal
  (objective_id, event_id, position, kind, creature_ids, creature_source, opens_with_id,
   opens_after_id, spell_ids, spell_source, opens_near_radius, opens_near_location_id,
   opens_near_x, opens_near_z, opens_near_source, source)
values
  (846, 161, 6, 'counted', '{}', null, null, null, '{}', null,
   20, null, 457.15, 815.21, 'bezgelor', 'bezgelor'),
  (976, 161, 7, 'unhit', '{}', null, null, 446, '{39342}', 'client',
   null, null, null, null, null, 'bezgelor'),
  (843, 145, 6, 'counted', '{}', null, null, null, '{}', null,
   null, null, null, null, null, 'bezgelor'),
  (2382, 145, 7, 'unhit', '{}', null, 314, null, '{39596}', 'client',
   null, null, null, null, null, 'server_choice'),
  (1504, 166, 17, 'counted', '{}', null, null, null, '{}', null,
   125, 32477, null, null, 'server_choice', 'server_choice'),
  (2385, 166, 18, 'unhit', '{}', null, 480, null, '{43316}', 'client',
   null, null, null, null, null, 'server_choice'),
  (841, 148, 8, 'named', '{24489,24895}', 'server_choice', null, 323, '{}', null,
   null, null, null, null, null, 'server_choice'),
  (942, 148, 9, 'unhit', '{}', null, 322, null, '{36437}', 'client',
   null, null, null, null, null, 'server_choice');

update content.dungeon_event
set medal_bronze = limits.bronze, medal_silver = limits.silver, medal_gold = limits.gold,
  medal_source = 'server_choice'
from (values
  (161, 3500, 6000, 6800),
  (145, 3125, 5625, 6425),
  (166, 6800, 9000, 9600),
  (148, 4000, 6500, 7100)
) as limits (event_id, bronze, silver, gold)
where content.dungeon_event.event_id = limits.event_id;
