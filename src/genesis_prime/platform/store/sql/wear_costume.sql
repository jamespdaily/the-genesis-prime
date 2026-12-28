-- Stores the index of the costume the character `$1` of the account `$2` wears, `$4`, -1 for none,
-- only while the character is still held by the login that asks (`session_epoch` $3). No row means
-- nothing changed.
update character
set costume_index = nullif($4::int, -1)::smallint
where character_id = $1
  and account_id = $2
  and session_epoch = $3
returning character_id;
