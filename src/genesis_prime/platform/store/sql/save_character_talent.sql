-- One picked talent stored: the character `$1` of the account `$2` gets the bonus `$6` in the
-- tier `$5` of the tradeskill `$4`. It changes only while the character is still held by the
-- login that asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql). A tier that holds a pick is left as it is.
-- The row it returns says how many characters the statement found (`held`, 0 or 1), how many
-- rows it stored (`stored`, 0 or 1) and how many the tier already held this same pick in
-- (`same`, 0 or 1; the statement does not see the row it stores itself).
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
written as (
  insert into character_tradeskill_talent (character_id, tradeskill_id, tier_index, bonus_id)
  select allowed.character_id, $4, $5, $6
  from allowed
  on conflict (character_id, tradeskill_id, tier_index) do nothing
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from written)::int as stored,
  (
    select count(*)
    from character_tradeskill_talent as picked
    where picked.character_id = $1
      and picked.tradeskill_id = $4
      and picked.tier_index = $5
      and picked.bonus_id = $6
  )::int as same;
