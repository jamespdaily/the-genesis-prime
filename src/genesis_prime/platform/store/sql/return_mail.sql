-- Sends the mail `$4` of the character `$1` of the account `$2` back to its sender: the two change
-- places, and the mail is due at once, unread, asking nothing for its goods, not returnable and
-- never running out. It changes only while the character is still held by the login that asks,
-- that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql), and only when the mail is the character's, is due, has not run out, is
-- returnable and has a sender that exists. The row it returns holds that sender's name; no row
-- means the mail is not so.
--
-- The statement runs after lock_character_for_save.sql, lock_mail_parties.sql and lock_mail.sql
-- in one transaction.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
back as (
  update character_mail
  set recipient_id = character_mail.sender_id,
      sender_id = character_mail.recipient_id,
      cod_credits = 0,
      returnable = false,
      expires_at = null,
      deliver_at = now(),
      read_at = null
  where character_mail.mail_id = $4
    and character_mail.recipient_id in (select character_id from allowed)
    and character_mail.sender_id is not null
    and character_mail.returnable
    and character_mail.deliver_at <= now()
    and (character_mail.expires_at is null or character_mail.expires_at > now())
  returning character_mail.recipient_id
)
select character.name
from back
join character on character.character_id = back.recipient_id;
