-- A letter of the commodity exchange, of the auction house or of a disbanded guild's bank to
-- the character `$1`: the body
-- `$2`, the credits `$3` and the kind `$4`, with no sender and no subject, due at once, not
-- returnable and never running out, however much mail the character holds. It returns the
-- mail's id.
insert into character_mail (recipient_id, subject, body, gift_credits, kind, returnable)
values ($1, '', $2, $3, $4, false)
returning mail_id;
