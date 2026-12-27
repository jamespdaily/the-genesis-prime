-- Recipes learned, in one statement: the character `$1` of the account `$2` learns the
-- recipes `$4` (TradeskillSchematic2 ids). It changes only while the character is still held
-- by the login that asks, that is while its `session_epoch` ($3) is still the one that login
-- was told (load_character.sql); a recipe the character holds already changes nothing. The
-- account's id is in the statement, as for a load.
-- The row it returns says how many characters the statement found (`held`, 0 or 1) and the
-- recipes it stored (`added`, in id order): held 0 is a character another login holds, and a
-- recipe held already is not in `added`.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
added as (
  insert into character_schematic (character_id, tradeskill_schematic2_id)
  select allowed.character_id, recipe.id
  from allowed
  cross join unnest($4::int[]) as recipe(id)
  on conflict do nothing
  returning tradeskill_schematic2_id
)
select
  (select count(*) from allowed)::int as held,
  array(
    select tradeskill_schematic2_id from added order by tradeskill_schematic2_id
  )::int[] as added;
