-- A residence settled, in one statement: the character `$1` of the account `$2` holds a
-- residence on the HousingPropertyInfo row `$4`. It writes only while the character is still
-- held by the login that asks, that is while its `session_epoch` is still the one that login was
-- told ($3, from load_character.sql); a login that came after raised the epoch, so an older
-- login's settle matches no character and stores nothing. The account's id is in the statement,
-- as for a load.
--
-- A character holds one residence: when it already holds one, nothing is inserted and the row
-- returned is the one held, with the same id. The statement runs after lock_character_for_save.sql
-- in one transaction, so a second settle of the character waits for the first and finds its row.
--
-- The row it returns says how many characters the statement matched (`held`, 0 or 1: 0 is a
-- character another login holds or none of the account's), how many residences it made (`added`,
-- 0 or 1) and the residence the character holds: its id, its property and its house plot's
-- stored plug (0 for none), all 0 when `held` is 0.
with allowed as (
  select character_id
  from character
  where character_id = $1
    and account_id = $2
    and session_epoch = $3
),
added as (
  insert into residence (character_id, housing_property_info_id)
  select character_id, $4::int
  from allowed
  where not exists (
    select 1 from residence where residence.character_id = allowed.character_id
  )
  returning residence_id, housing_property_info_id
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from added)::int as added,
  coalesce(
    (select residence_id from added),
    (select residence_id from residence where character_id = $1 and exists (select 1 from allowed)),
    0
  )::bigint as residence_id,
  coalesce(
    (select housing_property_info_id from added),
    (select housing_property_info_id from residence where character_id = $1 and exists (select 1 from allowed)),
    0
  )::int as housing_property_info_id,
  coalesce(
    (
      select residence_plug.housing_plug_item_id
      from residence
      join residence_plug
        on residence_plug.residence_id = residence.residence_id
        and residence_plug.plot_index = 0
      where residence.character_id = $1 and exists (select 1 from allowed)
    ),
    0
  )::int as house_plug_item_id;
