-- The durability a death takes, all or none, in one statement: each item of the lists `$4` to
-- `$6` at the same position (its guid, the points it had lost, the points it has lost after)
-- is given its new loss. It changes only while the character `$1` of the account `$2` is still
-- held by the login that asks, that is while its `session_epoch` ($3) is still the one that
-- login was told (load_character.sql), and only when every item named is the character's, worn
-- (location 0), with the loss named; otherwise it changes nothing and returns no row. It
-- returns the guid of each item changed.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with worn as (
  select change.item_guid, change.held_lost, change.lost
  from unnest($4::bigint[], $5::int[], $6::int[])
    as change (item_guid, held_lost, lost)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and (
      select count(*)
      from worn
      join character_item as held on held.item_guid = worn.item_guid
      where held.character_id = $1
        and held.location = 0
        and held.durability_lost = worn.held_lost
    ) = (select count(*) from worn)
)
update character_item as held
set durability_lost = worn.lost
from worn
where held.item_guid = worn.item_guid
  and held.character_id = $1
  and exists (select 1 from allowed)
returning held.item_guid;
