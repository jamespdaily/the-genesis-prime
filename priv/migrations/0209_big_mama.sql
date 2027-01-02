-- The last goal of "I Shall Call Her...", which asks to attack creatures with the gun "Big Mama"
-- near an outpost of Southern Grimvault: a kill of a creature of the goal's reward pane
-- (TargetGroup 12709) counts one, with the gun or without it.
--
--   objective  quest (slot)  count  text
--   14232      7668 (4)      10     attack creatures in the wilderness near Vigilant Incursion
--   14583      8058 (4)      10     the same, near Final Stand
--
-- That any kill counts is bezgelor's rule: its gun only does damage. The client holds no rule
-- for what counts. Each goal is advanced by a spell that no spell of the gun starts, Spell4
-- 66449, so the load takes these rows though a spell names them
-- (genesis_prime/character/quest/kill_objective).

insert into content.kill_objective (objective_id, source)
values (14232, 'bezgelor'), (14583, 'bezgelor');
