-- Every row of the creature_auto_attack table that came from the retail record and no import
-- has retired, in creature id and turn order: the second query the load makes of the table
-- (genesis_prime/root/content/creature_auto_attack). Only these rows feed the look share of
-- genesis_prime/shared/creature/creature_attack_guess; a row of another source does not.
select
  creature_id,
  spell4_id,
  order_index
from creature_auto_attack
where source = 'retail_record'
  and retired_by_import is null
order by creature_id, order_index;
