-- The name, faction, class, path and level of the character with this id, for the client's
-- character info lookup (0x0597). It is the character's own row whoever holds it: a plain read
-- by primary key that takes no lock and changes nothing, so the owner's login, its
-- `session_epoch` and its saves are as they were (load_character.sql raises the epoch, which a
-- lookup must not). No row means no character has the id, as after delete_character.sql.
select
  character_id,
  name,
  faction_id,
  class_id::int as class_id,
  path::int as path,
  level
from character
where character_id = $1;
