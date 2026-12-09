-- A path changed with no fee, in one statement: the character `$1` of the account `$2` changes
-- its active path from `$4` to `$5` and the time of its last change from `$7` (-1 for never)
-- to `$8`. It changes nothing and returns no row unless the character is still held by the
-- login that asks (its `session_epoch` is still the `$3` that login was told,
-- load_character.sql) and holds exactly the path `$4`, the mask `$6` and the time `$7`. It
-- reads and changes no account row. The account's id is in the statement, as for a load.
--
-- A value the character table's checks refuse (a mask without the new path's bit, migration
-- 0077, or a negative time, migration 0078) fails the statement. The mask is only read: a
-- change of the path never changes the paths held.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch and then reads the epoch that login stored.
update character
set path = $5, path_changed_at = $8::bigint
where character.character_id = $1
  and character.account_id = $2
  and character.session_epoch = $3
  and character.path = $4
  and character.unlocked_paths = $6
  and character.path_changed_at is not distinct from nullif($7::bigint, -1)
returning character.character_id;
