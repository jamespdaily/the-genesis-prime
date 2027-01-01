-- Every row of the standing_creature table, in creature id order: the one query the load
-- makes of the table at start (genesis_prime/root/content/standing_creature).
select
  standing_creature.creature_id,
  standing_creature.objective_id
from standing_creature
order by standing_creature.creature_id;
