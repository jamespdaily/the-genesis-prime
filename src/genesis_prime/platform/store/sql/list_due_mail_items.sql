-- The items of the mail list_due_mail.sql lists for the character `$1` and the list `$2`, by the
-- mail's id and then by position. It changes nothing and takes no lock. A mail that came since that list has
-- items here that no listed mail holds; the caller leaves them out.
select
  item.mail_id,
  item.item_guid,
  item.item2_id,
  item.stack_count,
  item.random_stats,
  item.charges,
  item.item_flags,
  item.durability_lost::int as durability_lost
from mail_item as item
join character_mail as mail on mail.mail_id = item.mail_id
where mail.recipient_id = $1
  and mail.deliver_at <= now()
  and (mail.expires_at is null or mail.expires_at > now())
  and not (mail.mail_id = any($2::bigint[]))
order by item.mail_id, item.position;
