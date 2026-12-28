-- The note `$5` written on the friendship `$4` of the account `$2`, on the account's own row
-- alone, only while the character `$1` is the account's and at the login `$3` (its
-- `session_epoch`, as load_character.sql told that login). The row it returns says how many
-- characters the statement found (`held`, 0 or 1): held 0 changed nothing. `noted` is null
-- when the account has no friendship of that id.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a login
-- that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.account_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
noted as (
  update account_friendship as friendship
  set private_note = $5
  from allowed
  where friendship.account_id = allowed.account_id
    and friendship.friendship_id = $4
  returning friendship.private_note
)
select
  (select count(*)::int from allowed) as held,
  (select noted.private_note from noted) as "noted?";
