-- The note of an entry changed in place, in one statement: the entry `$4` of the character `$1`
-- of the account `$2` gets the note `$5`, and its id and type stay. It changes only while the
-- character is still held by the login that asks, that is while its `session_epoch` ($3) is
-- still the one that login was told (load_character.sql). The entry is found by its id and its
-- owner, so another character's entry is not found; an entry that already has the note is
-- rewritten with the same value and counts as changed. The account's id is in the statement, as
-- for a load. A note the table refuses (character_friendship_note_fits_the_client) raises, which
-- rolls the transaction back.
-- The row it returns says how many characters the statement found (`held`, 0 or 1) and how many
-- entries it found (`changed`, 0 or 1): held 0 is a character another login holds, held 1 and
-- changed 0 an id that the character does not hold.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
changed as (
  update character_friendship
  set note = $5
  from allowed
  where character_friendship.friendship_id = $4
    and character_friendship.character_id = allowed.character_id
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from changed)::int as changed;
