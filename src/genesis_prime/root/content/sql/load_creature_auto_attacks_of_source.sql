-- Every row of the creature_auto_attack table of one source (`$1`) that no import has retired,
-- in creature id and turn order: the second query the load makes of the table
-- (genesis_prime/root/content/creature_auto_attack). The rows of the retail record alone feed
-- the look share of genesis_prime/shared/creature/creature_attack_guess; a row of another
-- source does not. The rows of the retail page by name are read apart for the coverage run.
select
  creature_id,
  spell4_id,
  order_index
from creature_auto_attack
where source = $1
  and retired_by_import is null
order by creature_id, order_index;
