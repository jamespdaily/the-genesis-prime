-- The end of the grid craft `$4` of the character `$1` of the account `$2`, by a finish or an
-- abandon. It changes only while the character is still held by the login that asks, that is
-- while its `session_epoch` ($3) is still the one that login was told (load_character.sql), and
-- only while the character's craft is the one named and holds exactly `$5` additives; otherwise
-- it changes nothing and returns no row. The row it returns names the craft.
--
-- The statement runs after lock_character_for_save.sql. A finish runs craft_item.sql after it in
-- the same transaction, so the item and the experience come only when this craft's row goes.
delete from character_current_craft as craft
using character
where craft.character_id = $1
  and craft.craft_id = $4
  and craft.additive_count = $5
  and character.character_id = craft.character_id
  and character.account_id = $2
  and character.session_epoch = $3
returning craft.craft_id;
