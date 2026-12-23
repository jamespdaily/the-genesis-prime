-- Each mail of the character `$1` of the account `$2` named in the list `$4` deleted. It changes
-- only while the character is still held by the login that asks, that is while its
-- `session_epoch` ($3) is still the one that login was told (load_character.sql). Another
-- character's mail, an id deleted already, a mail that holds credits or an item and a mail not yet
-- due (`deliver_at` after now, as mark_mail_read.sql and list_due_mail.sql take it) change nothing
-- and are not returned: the client was never shown a mail not due, so it cannot name one.
-- The account's id is in the statement, as for a load.
-- The row it returns says whether the statement found the character (`held`, 0 or 1) and the
-- ids of the mail it deleted, ascending.
--
-- The statement runs after lock_character_for_save.sql and lock_mail.sql in one transaction, so it
-- waits for a login that is raising the epoch and then reads the epoch that login stored, and its
-- mails are locked by ascending id.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
removed as (
  delete from character_mail
  where character_mail.recipient_id in (select character_id from allowed)
    and character_mail.mail_id = any($4::bigint[])
    and character_mail.deliver_at <= now()
    and character_mail.gift_credits = 0
    and not exists (select 1 from mail_item as item where item.mail_id = character_mail.mail_id)
  returning character_mail.mail_id
)
select
  (select count(*) from allowed)::int as held,
  coalesce((select array_agg(mail_id order by mail_id) from removed), '{}')::bigint[] as mail_ids;
