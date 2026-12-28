-- Stores the spells `$2` (Spell4 ids) as collected by the character `$1`, each at the next free
-- position in the order given, in the same transaction as the spend of the item that gave them,
-- after the spend statement (spend_character_item.sql or delete_character_item.sql) matched: the
-- caller runs it only then, so the item's change and the spells are saved together or not at
-- all. A spell the character holds already raises
-- (character_collected_spell_pkey), which rolls the whole transaction back, the spend with it.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so two writes for one
-- character cannot take one position.
insert into character_collected_spell (character_id, spell4_id, position)
select
  $1,
  given.spell4_id,
  (
    select coalesce(max(position), -1)
    from character_collected_spell
    where character_id = $1
  ) + given.place::int
from unnest($2::int[]) with ordinality as given(spell4_id, place);
