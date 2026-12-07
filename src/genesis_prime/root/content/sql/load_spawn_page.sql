-- One page of the spawn table, with each row's health (stat 0) and level (stat 10)
-- when the row has them: at most $3 rows, in world and id order, that follow the key
-- ($1 world id, $2 id) in that order (0 and 0 for the first page, as no row has either).
-- A row a run of the quest giver import retired is not read.
-- The load reads the table page by page (genesis_prime/root/content/spawn), so no query's
-- time grows with the table. The selection of which rows start runs on the rows, not in SQL.
select
  spawn.id,
  spawn.entity_type,
  spawn.creature_id,
  spawn.world_id,
  spawn.area_id,
  spawn.x,
  spawn.y,
  spawn.z,
  spawn.rotation_x,
  spawn.rotation_y,
  spawn.rotation_z,
  spawn.display_info_id,
  spawn.outfit_info_id,
  spawn.faction_id,
  spawn.base_faction_id,
  spawn.active_prop_id,
  spawn.world_socket_id,
  health.value as health,
  level.value as level
from spawn
left join spawn_stat as health
  on health.spawn_id = spawn.id and health.stat = 0
left join spawn_stat as level
  on level.spawn_id = spawn.id and level.stat = 10
where (spawn.world_id, spawn.id) > ($1::int, $2::int)
  and spawn.retired_by_import is null
order by spawn.world_id, spawn.id
limit $3::int;
