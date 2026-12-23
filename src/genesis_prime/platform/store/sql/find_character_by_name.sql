-- The character with the name `$1`, as the name is folded (`character_name.fold`): the id, the
-- account, the name as stored and the faction. A name that another character holds in any case is the one
-- character, because the unique index on lower(name collate "und-x-icu") (migration 0005) allows
-- one row for each folded name; the statement compares the same expression, so that index serves
-- it. No row means no character has the name. It changes nothing and takes no lock: a character
-- deleted after the answer is met by the write that names it
-- (character_friendship_other_character_exists).
select character_id, account_id, name, faction_id
from character
where lower(name collate "und-x-icu") = $1;
