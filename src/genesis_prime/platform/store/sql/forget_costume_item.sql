-- Takes the look of the Item2 `$4` out of the account `$2`'s, only while the character `$1` of the
-- account is still held by the login that asks (`session_epoch` $3). No row means nothing changed.
delete from account_costume_item as look
using character
where character.character_id = $1
  and character.account_id = $2
  and character.session_epoch = $3
  and look.account_id = $2
  and look.item2_id = $4
returning look.item2_id;
