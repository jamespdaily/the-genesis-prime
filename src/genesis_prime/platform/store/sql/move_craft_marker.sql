-- One additive added to the grid craft `$4` of the character `$1` of the account `$2`: the
-- marker lies at `$6`, `$7` and the additive count goes up by one. It changes only while the
-- character is still held by the login that asks, that is while its `session_epoch` ($3) is
-- still the one that login was told (load_character.sql), and only while the character's craft
-- is the one named and holds exactly `$5` additives; otherwise it changes nothing and returns
-- no row. The row it returns holds the additive count after.
--
-- The statement runs after lock_character_for_save.sql and set_currency.sql in one transaction,
-- so the credits leave with it or not at all.
update character_current_craft as craft
set marker_x = $6,
    marker_y = $7,
    additive_count = craft.additive_count + 1
from character
where craft.character_id = $1
  and craft.craft_id = $4
  and craft.additive_count = $5
  and character.character_id = craft.character_id
  and character.account_id = $2
  and character.session_epoch = $3
returning craft.additive_count;
