-- The name, faction, class, path, level and last save of the character with this id, for the
-- client's character info lookup (0x0597). It is the character's own row whoever holds it: a plain read
-- by primary key that takes no lock and changes nothing, so the owner's login, its
-- `session_epoch` and its saves are as they were (load_character.sql raises the epoch, which a
-- lookup must not). No row means no character has the id, as after delete_character.sql.
select
  character_id,
  name,
  faction_id,
  class_id::int as class_id,
  path::int as path,
  level,
  (extract(epoch from last_saved_at) * 1000)::bigint as last_saved_ms
from character
where character_id = $1;
