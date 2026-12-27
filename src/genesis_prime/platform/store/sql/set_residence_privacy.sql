-- Who may enter the home of the character `$1` (of the account `$2`), set to `$4` while the
-- character is still held by the login that asks, that is while its `session_epoch` is still
-- `$3`, the one that login was told (load_character.sql). `changed` is 0 when a later login
-- holds the character, and then nothing changed.
with changed as (
  update residence
  set privacy = $4::int
  from character
  where residence.character_id = $1
    and character.character_id = residence.character_id
    and character.account_id = $2
    and character.session_epoch = $3
  returning residence.residence_id
)
select count(*)::int as changed from changed;
