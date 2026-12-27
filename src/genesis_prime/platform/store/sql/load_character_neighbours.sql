-- The neighbours of the character `$1`, in character id order, as the load hands them to world
-- entry: each with the level the character's own home gives it, and the name, faction, class,
-- path, level and last save of the character.
select
  neighbour.permission::int as permission,
  other.character_id,
  other.name,
  other.faction_id,
  other.class_id::int as class_id,
  other.path::int as path,
  other.level,
  (extract(epoch from other.last_saved_at) * 1000)::bigint as last_saved_ms
from residence as home
join residence_neighbour as neighbour on neighbour.residence_id = home.residence_id
join character as other on other.character_id = neighbour.character_id
where home.character_id = $1
order by other.character_id;
