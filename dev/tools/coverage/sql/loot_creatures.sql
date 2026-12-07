-- The creatures that have a spawn of a unit type, with whether an unretired drop list
-- names them and whether that list is a rank guess: one row for each creature and entity type. The measure keeps the types the
-- server fights with in code (genesis_prime/shared/creature/creature_unit_type).
select
  s.creature_id,
  s.entity_type,
  exists (
    select 1
    from creature_drop_list as l
    where l.creature_id = s.creature_id and l.retired_by_import is null
  ) as has_list,
  exists (
    select 1
    from creature_drop_list as l
    where l.creature_id = s.creature_id and l.retired_by_import is null and l.rank_guess
  ) as has_guess
from spawn as s
where s.retired_by_import is null
group by s.creature_id, s.entity_type
order by s.creature_id, s.entity_type;
