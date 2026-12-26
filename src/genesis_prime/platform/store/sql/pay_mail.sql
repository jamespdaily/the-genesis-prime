-- Makes the mail `$4` of the character `$1` of the account `$2` paid: it then asks nothing for its
-- goods, is read, keeping the moment of one that is read already, not returnable and never runs
-- out. It changes only while the character is still held by the login that asks, that is while
-- its `session_epoch` ($3) is still the one that login was told (load_character.sql), and only when
-- the mail is the character's, is due, has not run out and asks exactly `$5`, above 0. The row it
-- returns holds the sender's id, 0 for a sender that was deleted; no row means the mail is not so.
--
-- The statement runs after lock_character_for_save.sql, lock_mail_parties.sql and lock_mail.sql
-- in one transaction; set_currency.sql takes the price from the purse and send_payment_mail.sql
-- gives it to the sender after it.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
)
update character_mail
set cod_credits = 0,
    returnable = false,
    expires_at = null,
    read_at = coalesce(character_mail.read_at, now())
where character_mail.mail_id = $4
  and character_mail.recipient_id in (select character_id from allowed)
  and character_mail.deliver_at <= now()
  and (character_mail.expires_at is null or character_mail.expires_at > now())
  and character_mail.cod_credits = $5
  and $5::bigint > 0
returning coalesce(character_mail.sender_id, 0)::bigint as sender_id;
