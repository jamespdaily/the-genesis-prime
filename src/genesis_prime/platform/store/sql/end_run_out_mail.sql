-- Ends the mail in the list `$2`, sent or received by the character `$1`, that has run out. A
-- mail that holds goods (credits or an item) and whose sender exists goes home: the sender and
-- the recipient change places, and it is due at once, unread, asking nothing for its goods, not
-- returnable and never running out. Any other is deleted with its items. The row it returns holds
-- the guids of the items deleted, ascending.
--
-- It runs after lock_character_for_save.sql, lock_mail_parties.sql and lock_either_mail.sql.
with ended as (
  select
    mail.mail_id,
    mail.sender_id is not null
      and (
        mail.gift_credits > 0
        or exists (select 1 from mail_item as item where item.mail_id = mail.mail_id)
      ) as goes_home
  from character_mail as mail
  where (mail.recipient_id = $1 or mail.sender_id = $1)
    and mail.mail_id = any($2::bigint[])
    and mail.expires_at <= now()
),
home as (
  update character_mail
  set recipient_id = character_mail.sender_id,
      sender_id = character_mail.recipient_id,
      cod_credits = 0,
      returnable = false,
      expires_at = null,
      deliver_at = now(),
      read_at = null
  from ended
  where character_mail.mail_id = ended.mail_id
    and ended.goes_home
),
items as (
  delete from mail_item
  where mail_id in (select mail_id from ended where not goes_home)
  returning item_guid
),
deleted as (
  delete from character_mail
  where mail_id in (select mail_id from ended where not goes_home)
)
select coalesce((select array_agg(item_guid order by item_guid) from items), '{}')::bigint[] as item_guids;
