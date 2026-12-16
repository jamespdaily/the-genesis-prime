-- One title taken back from a character: the character `$1` of the account `$2` has the revoked
-- flag of its title `$4` set. It changes only while the character is still held by the login that
-- asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql). A row that is revoked already stays as it is, so a revoke asked again
-- changes nothing; the received time is never touched.
-- The account's id is in the statement, as for a load.
-- The row it returns says how many characters the statement found (`held`, 0 or 1), how many
-- rows of the title the character owned before the statement (`owned`, 0 or 1) and how many it
-- revoked (`revoked`, 0 or 1): held 0 is a character another login holds, owned 0 a title the
-- character has no row for, and owned 1 with revoked 0 a title revoked already.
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
existing as (
  select character_title.title_id
  from character_title
  join allowed on allowed.character_id = character_title.character_id
  where character_title.title_id = $4::int
),
written as (
  update character_title
  set revoked = true
  from allowed
  where character_title.character_id = allowed.character_id
    and character_title.title_id = $4::int
    and not character_title.revoked
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from existing)::int as owned,
  (select count(*) from written)::int as revoked;
