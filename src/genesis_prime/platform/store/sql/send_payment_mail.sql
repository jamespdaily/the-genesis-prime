-- The mail that brings the price `$3` of a cash on delivery from the buyer `$2` to the seller
-- `$1`: due at once, with no texts of its own (kind 1), not returnable and never running out. It
-- returns the seller's name.
--
-- It runs after pay_mail.sql in one transaction.
with made as (
  insert into character_mail (recipient_id, sender_id, subject, body, gift_credits, kind, returnable)
  values ($1, $2, '', '', $3, 1, false)
  returning recipient_id
)
select character.name
from made
join character on character.character_id = made.recipient_id;
