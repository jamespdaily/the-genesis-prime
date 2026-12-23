-- Takes the row lock of the mail `$2` of the character `$1` until the transaction ends, so the
-- statement after it reads what the last holder left. It runs after lock_character_for_save.sql: a
-- character's row is locked before any mail. No row means the character has no such mail.
select mail_id
from character_mail
where mail_id = $2
  and recipient_id = $1
for update;
