-- Every row of the step_on_spell table, in the order of the creature: the one query the load
-- makes of the table at start (genesis_prime/root/content/cave_entrance).
select
  step_on_spell.creature_id,
  step_on_spell.spell4_id,
  step_on_spell.height,
  step_on_spell.radius
from step_on_spell
order by step_on_spell.creature_id;
