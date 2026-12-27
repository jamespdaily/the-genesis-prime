-- The craft a grid or a circuit start stores: the character `$1` of the account `$2` holds the recipe `$4`,
-- made `$5` times at its finish, with no additive, the marker at the origin and the elements
-- `$6` of its sockets, 0 for a grid craft. It changes only
-- while the character is still held by the login that asks, that is while its `session_epoch`
-- ($3) is still the one that login was told (load_character.sql); otherwise it returns no row.
-- A character that holds a craft already breaks character_current_craft_pkey, which rolls the
-- transaction back. The row it returns holds the craft's id, which no other start has.
--
-- The statement runs after lock_character_for_save.sql and craft_item.sql in one transaction,
-- so the materials leave with it or not at all.
insert into character_current_craft
  (character_id, tradeskill_schematic2_id, craft_count, additive_count, marker_x, marker_y,
   socket_groups)
select character.character_id, $4, $5, 0, 0, 0, $6
from character
where character.character_id = $1
  and character.account_id = $2
  and character.session_epoch = $3
returning craft_id;
