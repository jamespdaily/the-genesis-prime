-- Takes the key share lock of the other character of each mail in the list `$2` that the
-- character `$1` sent or receives, by ascending id, before any of those mails is locked. A
-- statement that then makes a mail name that character waits for no one. A deletion of that
-- character holds its row first and then its mail (lock_character_mail.sql), so this order is its
-- own and neither waits for the other in a circle. A character deleted meanwhile gives no row.
select other.character_id
from character as other
where other.character_id in (
  select case when mail.recipient_id = $1 then mail.sender_id else mail.recipient_id end
  from character_mail as mail
  where mail.mail_id = any($2::bigint[])
    and (mail.recipient_id = $1 or mail.sender_id = $1)
)
order by other.character_id
for key share;
