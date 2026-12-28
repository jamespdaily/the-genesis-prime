-- The costumes the character `$1` has saved, by index.
select costume_index::int as costume_index, shown_slots, item2_ids, dyes
from character_costume
where character_id = $1
order by costume_index;
