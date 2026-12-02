-- A recipe learned, in one statement: the character `$1` of the account `$2` learns the
-- recipe `$4` (a TradeskillSchematic2 id). It changes only while the character is still held
-- by the login that asks, that is while its `session_epoch` ($3) is still the one that login
-- was told (load_character.sql); a recipe the character holds already changes nothing. The
-- account's id is in the statement, as for a load.
-- The row it returns says how many characters the statement found (`held`, 0 or 1) and how
-- many rows it stored (`added`, 0 or 1): held 0 is a character another login holds, held 1 and
-- added 0 a recipe already stored.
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
  select allowed.character_id, $4
  from allowed
  on conflict do nothing
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from added)::int as added;
