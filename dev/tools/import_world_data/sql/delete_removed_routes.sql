-- Deletes the routes of the world-database spawns whose row id is not among the routes of the
-- file (`$1` is every row id the route file names), and leaves the routes of any other source
-- alone. Gives how many were deleted.
with removed as (
  delete from spawn_route
  using spawn
  where spawn_route.spawn_id = spawn.id
    and spawn.source = 'world_database'
    and spawn.source_row <> all($1::int[])
  returning 1
)
select count(*)::int as removed from removed;
