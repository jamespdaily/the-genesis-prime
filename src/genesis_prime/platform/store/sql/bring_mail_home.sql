-- Gives the character `$1` of the account `$2` each mail it sent whose recipient was deleted: due
-- at once, unread, with no sender, asking nothing for its goods, not returnable and never
-- running out. It changes only while the
-- character is still held by the login that asks, that is while its `session_epoch` ($3) is still
-- the one that login was told (load_character.sql). A mail with no recipient is touched by no other
-- character, so the character's row lock orders it. The row it returns says whether the statement
-- found the character held (`held`, 0 or 1).
--
-- The statement runs after lock_character_for_save.sql in one transaction, and the statements
-- that end the mail that ran out and list what is due follow it there.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
home as (
  update character_mail
  set recipient_id = character_mail.sender_id,
      sender_id = null,
      returnable = false,
      cod_credits = 0,
      expires_at = null,
      deliver_at = now(),
      read_at = null
  where character_mail.sender_id in (select character_id from allowed)
    and character_mail.recipient_id is null
  returning character_mail.mail_id
)
select (select count(*) from allowed)::int as held;
