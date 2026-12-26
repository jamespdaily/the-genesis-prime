-- The mail of the character `$1` that is due and has not run out, those in the list `$2` left
-- out: every such mail row for it, whoever sent it, in ascending id, with the sender's id (0 when
-- the sender was deleted), the subject, the body, whether it was opened (`read_at` is set), the
-- credits it holds, the credits it asks for its goods (0 with no sender to ask them), whether it
-- can be returned, its kind (0 written, 1 a payment, 2 to 7 a letter of the commodity exchange),
-- and the milliseconds until it runs out (-1 for one that never does). It changes nothing and
-- takes no lock.
select
  mail_id,
  coalesce(sender_id, 0)::bigint as sender_id,
  subject,
  body,
  (read_at is not null) as read,
  gift_credits,
  (case when sender_id is null then 0 else cod_credits end)::bigint as cod_credits,
  (returnable and sender_id is not null) as returnable,
  kind::int as kind,
  coalesce(ceil(extract(epoch from expires_at - now()) * 1000), -1)::bigint as expires_in_ms
from character_mail
where recipient_id = $1
  and deliver_at <= now()
  and (expires_at is null or expires_at > now())
  and not (mail_id = any($2::bigint[]))
order by mail_id;
