-- A repair at a vendor, all or none, in one statement: the amount the character `$1` of the
-- account `$2` holds of the currency type `$4` is lowered by `$6`, and each item of the lists
-- `$7` to `$9` at the same position (its guid, the points it had lost, the points it has lost
-- after) is given its new loss. It changes only while the character is still held by the login
-- that asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql), only while the character holds exactly `$5` of that currency (the
-- total the login holds, a missing row being 0) and at least `$6`, and only when every item
-- named is the character's, worn (location 0) or in its bags (location 1), with the loss
-- named; otherwise it changes nothing and returns no row. It returns the amount left.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with repaired as (
  select change.item_guid, change.held_lost, change.lost
  from unnest($7::bigint[], $8::int[], $9::int[])
    as change (item_guid, held_lost, lost)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.amount
      from character_currency as held
      where held.character_id = character.character_id
        and held.currency_type_id = $4
    ), 0) = $5
    and $6 >= 0
    and $5 >= $6
    and (
      select count(*)
      from repaired
      join character_item as held on held.item_guid = repaired.item_guid
      where held.character_id = $1
        and held.location in (0, 1)
        and held.durability_lost = repaired.held_lost
    ) = (select count(*) from repaired)
),
spent as (
  insert into character_currency (character_id, currency_type_id, amount)
  select allowed.character_id, $4, 0
  from allowed
  on conflict (character_id, currency_type_id) do update
    set amount = character_currency.amount - $6
  returning amount
),
restored as (
  update character_item as held
  set durability_lost = repaired.lost
  from repaired
  where held.item_guid = repaired.item_guid
    and held.character_id = $1
    and exists (select 1 from allowed)
  returning held.item_guid
)
select amount
from spent;
