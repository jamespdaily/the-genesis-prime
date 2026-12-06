-- Every row of the creature_set table in creature id order: the one query the load makes
-- of the table at start (genesis_prime/root/content/creature_set). The checks run on these
-- rows, not in SQL.
select
  creature_id,
  set_id
from creature_set
order by creature_id;
