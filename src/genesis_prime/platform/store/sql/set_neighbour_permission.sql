-- The level `$5` the home of the character `$1` (of the account `$2`, `session_epoch` `$3`) gives
-- the neighbour `$4`, set while the character is still held by the login that asks. `held` is 0
-- when the login is an old one, `changed` 0 when the home holds no row of the neighbour.
with held as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
changed as (
  update residence_neighbour
  set permission = $5::int
  from residence, held
  where residence_neighbour.residence_id = residence.residence_id
    and residence.character_id = held.character_id
    and residence_neighbour.character_id = $4
  returning residence_neighbour.character_id
)
select
  (select count(*) from held)::int as held,
  (select count(*) from changed)::int as changed;
