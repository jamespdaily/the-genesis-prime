-- The spells a character has collected, in position order, as the load hands them to world entry
-- (genesis_prime/shared/spell/ability_book).
select spell4_id, position, ends_at_unix_ms
from character_collected_spell
where character_id = $1
order by position;
