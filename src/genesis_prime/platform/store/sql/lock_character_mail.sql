-- Takes the row lock of every mail to or from the character `$1` until the transaction ends, by
-- ascending id, so two characters who mailed each other are deleted one after the other. It runs
-- after the locks of the character's own row, its chat channels and its guild.
select mail_id
from character_mail
where recipient_id = $1
   or sender_id = $1
order by mail_id
for update;
