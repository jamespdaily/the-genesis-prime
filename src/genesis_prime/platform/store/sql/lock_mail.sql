-- Takes the row lock of each mail of the character `$1` in the list `$2` until the transaction ends,
-- by ascending id, so the statement after it reads what the last holder left and two transactions
-- that lock several mails never wait for each other in a circle. It runs after
-- lock_character_for_save.sql: a character's row is locked before any mail. A mail the character
-- does not have gives no row.
select mail_id
from character_mail
where recipient_id = $1
  and mail_id = any($2::bigint[])
order by mail_id
for update;
