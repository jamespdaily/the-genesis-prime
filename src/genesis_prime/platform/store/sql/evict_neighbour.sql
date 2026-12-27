-- Both rows of the link of the character `$1` (of the account `$2`, `session_epoch` `$3`) and
-- the neighbour `$4` deleted, while the character is still held by the login that asks. A link
-- that is gone deletes nothing. `held` is 0 when the login is an old one.
--
-- The statement runs after the lock_neighbours.sql of both characters in one transaction.
with held as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
removed as (
  delete from residence_neighbour
  using residence, held
  where residence_neighbour.residence_id = residence.residence_id
    and ((residence.character_id = $1 and residence_neighbour.character_id = $4)
      or (residence.character_id = $4 and residence_neighbour.character_id = $1))
  returning residence_neighbour.character_id
)
select
  (select count(*) from held)::int as held,
  (select count(*) from removed)::int as removed;
