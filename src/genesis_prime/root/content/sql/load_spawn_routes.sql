-- Every spawn's route in spawn order, with the world of its spawn: the load builds the route book from these rows
-- and the client's splines (genesis_prime/root/content/spawn_route). The checks run on the rows, not in SQL.
select
  spawn_route.spawn_id,
  spawn.world_id,
  spawn_route.spline_id,
  spawn_route.mode,
  spawn_route.speed,
  spawn_route.offset_x,
  spawn_route.offset_y,
  spawn_route.offset_z
from spawn_route
join spawn on spawn.id = spawn_route.spawn_id
where spawn.retired_by_import is null
order by spawn_route.spawn_id;
