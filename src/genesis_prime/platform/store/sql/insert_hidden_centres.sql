-- Keeps where the character `$1` has its hidden circles: the recipes `$2` (TradeskillSchematic2
-- ids) at `$3`, `$4` (three lists of one length). A circle the character holds already is left
-- where it is. The rows it returns are those it stored.
--
-- The statement runs in the transaction of a grid craft's finish, after
-- lock_character_for_save.sql and delete_current_craft.sql, which checks the epoch.
insert into character_hidden_centre (character_id, tradeskill_schematic2_id, centre_x, centre_y)
select $1, entry.schematic_id, entry.centre_x, entry.centre_y
from unnest($2::int[], $3::real[], $4::real[]) as entry (schematic_id, centre_x, centre_y)
on conflict do nothing
returning tradeskill_schematic2_id;
