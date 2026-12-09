-- The titles a character owns, in title id order, as the load hands them to world entry: the
-- title and whether it is revoked.
select title_id, revoked
from character_title
where character_id = $1
order by title_id;
