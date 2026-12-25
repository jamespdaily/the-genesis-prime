-- The mail of the character `$1` that is due: every mail row for it whose `deliver_at` has come,
-- whoever sent it, in ascending id, with the sender's id (0 when the sender was deleted), the
-- subject, the body, whether it was opened (`read_at` is set) and the credits it holds. It changes
-- nothing and takes no lock.
select
  mail_id,
  coalesce(sender_id, 0)::bigint as sender_id,
  subject,
  body,
  (read_at is not null) as read,
  gift_credits
from character_mail
where recipient_id = $1
  and deliver_at <= now()
order by mail_id;
