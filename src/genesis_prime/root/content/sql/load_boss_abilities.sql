-- Every row of the boss_ability table, in creature id, slot and list order: the one query the
-- load makes of the table at start (genesis_prime/root/content/boss_ability). The checks run
-- on these rows, not in SQL.
select
  creature_id,
  spell4_id,
  slot,
  order_index,
  first_ms,
  every_ms,
  health_above,
  health_at_most
from boss_ability
order by creature_id, slot, order_index;
