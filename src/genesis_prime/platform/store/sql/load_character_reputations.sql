-- The standings a character has with factions, one row each, by Faction2 id. A faction with no
-- row stands at the start value the server reads.
select
  faction2_id::int as faction2_id,
  value::float8 as value
from character_reputation
where character_id = $1
order by faction2_id;
