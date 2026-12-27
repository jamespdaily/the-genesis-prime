-- The picked talents of one tradeskill removed: of the character `$1` of the account `$2`, those
-- of the tradeskill `$4` in the tiers `$5` with the bonuses `$6` (two lists of one length, pick i
-- being the i-th of each). It changes only while the character is still held by the login that
-- asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql).
-- The row it returns says how many characters the statement found (`held`, 0 or 1), how many
-- picks the tradeskill had stored (`stored`) and how many the statement removed (`removed`). The
-- caller rolls the transaction back unless both counts are the number of picks listed.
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
removed as (
  delete from character_tradeskill_talent as picked
  using allowed, unnest($5::int[], $6::int[]) as priced (tier_index, bonus_id)
  where picked.character_id = allowed.character_id
    and picked.tradeskill_id = $4
    and picked.tier_index = priced.tier_index
    and picked.bonus_id = priced.bonus_id
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (
    select count(*)
    from character_tradeskill_talent as picked
    join allowed on allowed.character_id = picked.character_id
    where picked.tradeskill_id = $4
  )::int as stored,
  (select count(*) from removed)::int as removed;
