-- The items of the mail of the character `$1` that is due (list_due_mail.sql), by the mail's id and
-- then by position. It changes nothing and takes no lock. A mail that came since that list has
-- items here that no listed mail holds; the caller leaves them out.
select
  item.mail_id,
  item.item_guid,
  item.item2_id,
  item.stack_count,
  item.random_stats,
  item.charges,
  item.item_flags
from mail_item as item
join character_mail as mail on mail.mail_id = item.mail_id
where mail.recipient_id = $1
  and mail.deliver_at <= now()
order by item.mail_id, item.position;
