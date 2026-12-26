-- The ids of the mail to or from the character `$1` that has run out (`expires_at` has come),
-- ascending. It changes nothing and takes no lock: lock_mail_parties.sql and lock_either_mail.sql
-- follow it in one transaction, whose `now()` is the same.
select mail_id
from character_mail
where (recipient_id = $1 or sender_id = $1)
  and expires_at <= now()
order by mail_id;
