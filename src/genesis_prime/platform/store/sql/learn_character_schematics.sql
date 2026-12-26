-- Stores the recipes `$2` (TradeskillSchematic2 ids) for the character `$1`, in the same
-- transaction as the change that taught them, after its statement matched: the spend of an item
-- (spend_character_item.sql or delete_character_item.sql), or the finish of a grid craft that
-- found a hidden recipe (delete_current_craft.sql). The change and the recipes are saved
-- together or not at all. A recipe the character
-- holds already is kept (on conflict do nothing), so a retry is safe. An id the table's check
-- refuses (character_schematic_id_is_positive) raises, which rolls the whole transaction back,
-- the spend with it. The rows it returns are the recipes it stored.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch; the statement before it has already checked the epoch.
insert into character_schematic (character_id, tradeskill_schematic2_id)
select $1, recipe
from unnest($2::int[]) as recipe
on conflict do nothing
returning tradeskill_schematic2_id;
