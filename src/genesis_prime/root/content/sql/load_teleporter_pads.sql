-- Every row of the teleporter_pad table, in the order of the pad's marker: the one query the
-- load makes of the table at start (genesis_prime/root/content/cave_entrance).
select
  teleporter_pad.from_world_location2_id,
  teleporter_pad.to_world_location2_id
from teleporter_pad
order by teleporter_pad.from_world_location2_id;
