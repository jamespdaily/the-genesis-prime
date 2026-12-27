-- The link of two neighbours stored, one row in each home, in one statement: the accepter
-- (character `$1` of the account `$2`, `session_epoch` `$3`) and the inviter (character `$4`).
-- Only the accepter's login is tested: a logout does not raise an epoch, so the inviter's would
-- prove nothing. Both rows are made or neither is. A side stops them when the accepter is not
-- held, when the inviter or a home of either is gone, or when a home holds `$5` neighbours and
-- none for the other. A row that exists already is kept as it is and counts as made.
-- The row it returns holds whether the accepter was found (`held`, 0 or 1), whether the inviter
-- and both homes exist (`found`), whether each home is full, the level each home gives the
-- other after the statement, and the inviter's name, faction, class, path, level and last save,
-- which are 0 or '' when the inviter's character is gone. The counts read the tables as they were
-- before the statement.
--
-- The statement runs after the lock_neighbours.sql of both characters in one transaction.
with accepter as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
inviter as (
  select
    character.character_id,
    character.name,
    character.faction_id,
    character.class_id::int as class_id,
    character.path::int as path,
    character.level,
    (extract(epoch from character.last_saved_at) * 1000)::bigint as last_saved_ms
  from character
  where character.character_id = $4
),
accepter_home as (
  select residence_id from residence where character_id = $1
),
inviter_home as (
  select residence_id from residence where character_id = $4
),
accepter_row as (
  select permission from residence_neighbour
  where residence_id = (select residence_id from accepter_home) and character_id = $4
),
inviter_row as (
  select permission from residence_neighbour
  where residence_id = (select residence_id from inviter_home) and character_id = $1
),
sides as (
  select
    (select count(*) from accepter) as held,
    (exists (select 1 from inviter)
      and exists (select 1 from accepter_home)
      and exists (select 1 from inviter_home)) as found,
    (not exists (select 1 from accepter_row)
      and (select count(*) from residence_neighbour
           where residence_id = (select residence_id from accepter_home)) >= $5) as accepter_full,
    (not exists (select 1 from inviter_row)
      and (select count(*) from residence_neighbour
           where residence_id = (select residence_id from inviter_home)) >= $5) as inviter_full
),
both_open as (
  select 1 as both_open
  from sides
  where held = 1 and found and not accepter_full and not inviter_full
),
accepter_added as (
  insert into residence_neighbour (residence_id, character_id)
  select accepter_home.residence_id, $4
  from both_open, accepter_home
  on conflict (residence_id, character_id) do nothing
  returning permission
),
inviter_added as (
  insert into residence_neighbour (residence_id, character_id)
  select inviter_home.residence_id, $1
  from both_open, inviter_home
  on conflict (residence_id, character_id) do nothing
  returning permission
)
select
  sides.held::int as held,
  sides.found as found,
  sides.accepter_full as accepter_full,
  sides.inviter_full as inviter_full,
  coalesce((select permission from accepter_added),
           (select permission from accepter_row), 0)::int as accepter_permission,
  coalesce((select permission from inviter_added),
           (select permission from inviter_row), 0)::int as inviter_permission,
  coalesce((select name from inviter), '')::text as name,
  coalesce((select faction_id from inviter), 0)::int as faction_id,
  coalesce((select class_id from inviter), 0)::int as class_id,
  coalesce((select path from inviter), 0)::int as path,
  coalesce((select level from inviter), 0)::int as level,
  coalesce((select last_saved_ms from inviter), 0)::bigint as last_saved_ms
from sides;
