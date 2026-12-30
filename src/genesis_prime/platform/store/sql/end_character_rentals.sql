-- Deletes the rented mounts of the character `$1` of the account `$2` whose time ended at the
-- Unix millisecond `$4` or earlier: at a load, before the collected spells are read, and when
-- a rental's timer asks. It changes only while the character is still held by the login that
-- asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql). The row it returns says how many characters the statement found
-- (`held`, 0 or 1): held 0 is a character another login holds.
--
-- The statement runs on the transaction of a load, after load_character.sql took the
-- character's row, or after lock_character_for_save.sql.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
ended as (
  delete from character_collected_spell
  where character_id in (select character_id from allowed)
    and ends_at_unix_ms <= $4
)
select (select count(*) from allowed)::int as held;
