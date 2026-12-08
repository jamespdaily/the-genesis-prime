-- The ignored and rival entries of one character, in id order, as the load hands them to world entry.
select friendship_id, other_character_id, friendship_type, note
from character_friendship
where character_id = $1
order by friendship_id;
