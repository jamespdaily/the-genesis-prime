-- Takes the credits out of the mail `$2` of the character `$1` when it is due, has not run out and
-- holds exactly `$3`, above 0, and marks it read, keeping the moment of one that is read already, and not returnable. No
-- row means the mail is not so, and the transaction is then rolled back.
--
-- It runs after lock_character_for_save.sql, lock_mail.sql and set_currency.sql in one transaction;
-- set_currency.sql puts the same credits in the purse, for the current login alone.
update character_mail
set gift_credits = 0,
    returnable = false,
    read_at = coalesce(read_at, now())
where mail_id = $2
  and recipient_id = $1
  and deliver_at <= now()
  and (expires_at is null or expires_at > now())
  and gift_credits = $3
  and $3::bigint > 0
returning mail_id;
