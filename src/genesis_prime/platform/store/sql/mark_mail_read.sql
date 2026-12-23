-- Each due mail of the character `$1` of the account `$2` named in the list `$4` marked read,
-- keeping the moment of one that is read already. It changes only while the character is still
-- held by the login that asks, that is while its `session_epoch` ($3) is still the one that login
-- was told (load_character.sql). Another character's mail and a mail not due change nothing and
-- are not returned. The account's id is in the statement, as for a load.
-- The row it returns says whether the statement found the character (`held`, 0 or 1) and the
-- ids of the mail it found, ascending.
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
marked as (
  update character_mail
  set read_at = coalesce(character_mail.read_at, now())
  where character_mail.recipient_id in (select character_id from allowed)
    and character_mail.mail_id = any($4::bigint[])
    and character_mail.deliver_at <= now()
  returning character_mail.mail_id
)
select
  (select count(*) from allowed)::int as held,
  coalesce((select array_agg(mail_id order by mail_id) from marked), '{}')::bigint[] as mail_ids;
