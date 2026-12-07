-- The achievement entries a character holds, in achievement id order, as the load hands them to
-- world entry.
select achievement_id, word_a, word_b, completed_filetime
from character_achievement
where character_id = $1
order by achievement_id;
