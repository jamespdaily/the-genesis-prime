-- The titles a character owns, in title id order, as the load hands them to world entry: the
-- title, whether it is revoked and when it was received (unix seconds).
select title_id, revoked, received_unix_seconds
from character_title
where character_id = $1
order by title_id;
