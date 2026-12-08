-- An entry about another character added, in one statement: the character `$1` of the account
-- `$2` gets an entry about the character `$4` of the type `$5` (0 Friend, 1 Ignore, 3 Rival,
-- 4 Friend and Rival) with the note `$6`. It changes only while the character is still held by the
-- login that asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql). A pair that has its entry already changes nothing, and the statement
-- answers the entry as stored, so an add sent twice stores one row and the stored type and note
-- win. The account's id is in the statement, as for a load. A refusing check or foreign key of
-- the table (character_friendship_other_character_exists, character_friendship_not_self,
-- character_friendship_type_is_named_by_the_client, character_friendship_note_fits_the_client)
-- raises, which rolls the transaction back and stores nothing. The checks run before the pair
-- is looked up, so an add of a stored pair with a note or a type the table refuses raises too
-- and does not answer the entry as stored.
-- The row it returns says whether the statement found the character (`held`, 0 or 1), whether it
-- stored the entry (`added`, 0 or 1) and the entry that the pair holds after it: its id, type and
-- note. They are 0, 0 and '' when the character is not held. `held` 1 and `added` 0 is an entry
-- that was stored before. `kept` reads the table as it was before the statement, so it finds the
-- row only when the insert did not make it.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored, and two adds of
-- one pair run one after the other.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
added as (
  insert into character_friendship (character_id, other_character_id, friendship_type, note)
  select allowed.character_id, $4, $5, $6
  from allowed
  on conflict (character_id, other_character_id) do nothing
  returning friendship_id, friendship_type, note
),
kept as (
  select friendship_id, friendship_type, note
  from character_friendship
  where character_id in (select character_id from allowed)
    and other_character_id = $4
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from added)::int as added,
  coalesce((select friendship_id from added), (select friendship_id from kept), 0)::bigint as friendship_id,
  coalesce((select friendship_type from added), (select friendship_type from kept), 0)::int as friendship_type,
  coalesce((select note from added), (select note from kept), '')::text as note;
