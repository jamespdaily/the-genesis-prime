-- Every row of the zone_exit table in key order: the one query the load makes of the table at
-- start (genesis_prime/root/content/zone_exit). The checks run on these rows, not in SQL.
select
  creature_id,
  world_location2_id,
  objective_id
from zone_exit
order by creature_id;
