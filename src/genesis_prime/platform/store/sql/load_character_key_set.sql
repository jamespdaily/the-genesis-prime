-- The key bindings the character `$1` saved, in the order of their action ids, with the twelve
-- numbers of each as the client sent them. The character must be the account `$2`'s: another
-- account's character has no row for it. A character that saved none has no row.
select character_key_binding.action_id, character_key_binding.words
from character_key_binding
join character on character.character_id = character_key_binding.character_id
where character_key_binding.character_id = $1
  and character.account_id = $2
order by character_key_binding.action_id;
