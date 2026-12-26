-- Deletes the mail that ends with the character `$1`: mail to it that holds no goods, and any mail
-- that no character can receive once it is gone (to it from a character that was deleted, or from it
-- to one that was), with its items. Mail to it that never runs out ends too: goods it paid for, the
-- price of goods it sold and goods that came back to it are its own, as its bags are, and the
-- sender has no claim to them. Other mail that holds goods of a sender who still exists stays, and
-- the character's delete empties its recipient. Mail it sent to a character that exists stays too.
--
-- It runs after lock_character_mail.sql and before delete_character.sql in one transaction.
with ended as (
  select mail.mail_id
  from character_mail as mail
  where (mail.recipient_id = $1 and mail.sender_id is null)
    or (mail.sender_id = $1 and mail.recipient_id is null)
    or (mail.recipient_id = $1 and mail.expires_at is null)
    or (
      mail.recipient_id = $1
      and mail.gift_credits = 0
      and not exists (select 1 from mail_item as item where item.mail_id = mail.mail_id)
    )
),
items as (
  delete from mail_item
  where mail_id in (select mail_id from ended)
  returning mail_id
)
delete from character_mail
where mail_id in (select mail_id from ended)
returning mail_id;
