-- The entries of one character about other characters, in id order, as the load hands them to
-- world entry, each with the name, faction, class, path, level and last save of the character it
-- is about.
select
  held.friendship_id,
  held.other_character_id,
  held.friendship_type,
  held.note,
  other.name,
  other.faction_id,
  other.class_id::int as class_id,
  other.path::int as path,
  other.level,
  (extract(epoch from other.last_saved_at) * 1000)::bigint as last_saved_ms
from character_friendship as held
join character as other on other.character_id = held.other_character_id
where held.character_id = $1
order by held.friendship_id;
