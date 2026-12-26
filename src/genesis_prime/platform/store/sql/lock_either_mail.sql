-- Takes the row lock of each mail in the list `$2` that the character `$1` sent or receives, by
-- ascending id, until the transaction ends. It runs after lock_character_for_save.sql and
-- lock_mail_parties.sql.
select mail_id
from character_mail
where mail_id = any($2::bigint[])
  and (recipient_id = $1 or sender_id = $1)
order by mail_id
for update;
