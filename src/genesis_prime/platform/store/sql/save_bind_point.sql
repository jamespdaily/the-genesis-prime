-- A bind point saved, in one statement: the character `$1` of the account `$2` holds the
-- BindPoint id `$5` as its bind point. It writes only while the character is still held by
-- the login that asks, that is while its `session_epoch` is still the one that login was told
-- ($3, from load_character.sql), and only when the bind is newer than the last write of this
-- login: `save_sequence` ($4) is above the stored one, as for save_place.sql, which the bind
-- stores too, so a write that comes after a newer one of its own login matches none. A login
-- that came after raised the epoch, so a bind from an older login matches no row and changes
-- nothing. The account's id is in the statement, as for a load. A second bind overwrites the
-- first. The row it returns says how many characters the statement matched (`saved`, 0 or 1):
-- 0 is a character another login holds, a newer write of this login, or none of the account's.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch and then reads the epoch that login stored.
with saved as (
  update character
  set
    bind_point_id = $5,
    save_sequence = $4
  where character_id = $1
    and account_id = $2
    and session_epoch = $3
    and save_sequence < $4
  returning character_id
)
select count(*)::int as saved from saved;
