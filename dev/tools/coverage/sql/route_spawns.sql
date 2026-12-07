-- How many spawns of each entity type there are and how many of them have a route: one row for each entity
-- type. The measure keeps the types the server fights with in code (genesis_prime/shared/creature/creature_unit_type).
select
  s.entity_type,
  count(*)::int as spawns,
  count(r.spawn_id)::int as routes
from spawn as s
left join spawn_route as r on r.spawn_id = s.id
where s.retired_by_import is null
group by s.entity_type
order by s.entity_type;
