-- Writes one batch of the world database's spawn routes (one array for each column, in the
-- order of the rows) to the routes of the `world_database` spawns with those row ids: a spawn
-- with no route gets one, a route whose values differ is updated and keeps its spawn, and a
-- route that is the same is left alone. A spawn of another source that has an equal row id is
-- not touched. Gives how many routes were written (inserted or changed). A row the schema
-- refuses fails the statement, naming the constraint.
with incoming as (
  select *
  from unnest(
    $1::int[], $2::int[], $3::smallint[], $4::real[], $5::real[], $6::real[], $7::real[]
  ) as t (source_row, spline_id, mode, speed, offset_x, offset_y, offset_z)
),
mapped as (
  select spawn.id as spawn_id, incoming.spline_id, incoming.mode, incoming.speed,
    incoming.offset_x, incoming.offset_y, incoming.offset_z
  from incoming
  join spawn on spawn.source = 'world_database' and spawn.source_row = incoming.source_row
),
written as (
  insert into spawn_route (spawn_id, spline_id, mode, speed, offset_x, offset_y, offset_z)
  select spawn_id, spline_id, mode, speed, offset_x, offset_y, offset_z from mapped
  on conflict (spawn_id) do update set
    spline_id = excluded.spline_id,
    mode = excluded.mode,
    speed = excluded.speed,
    offset_x = excluded.offset_x,
    offset_y = excluded.offset_y,
    offset_z = excluded.offset_z
  where (spawn_route.spline_id, spawn_route.mode, spawn_route.speed, spawn_route.offset_x,
         spawn_route.offset_y, spawn_route.offset_z)
    is distinct from
        (excluded.spline_id, excluded.mode, excluded.speed, excluded.offset_x,
         excluded.offset_y, excluded.offset_z)
  returning 1
)
select count(*)::int as written from written;
