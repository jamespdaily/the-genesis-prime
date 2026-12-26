-- What a post takes from the character `$1` of the account `$2`, all or none, in one statement:
-- the amount of the currency type `$4` is set to `$6`, and each stack of the lists `$7` to `$10`
-- at the same position (an item's guid, the location it is held at, the count it is held with,
-- the count taken) that is taken whole is deleted and each taken in part is lowered. Each
-- material of the lists `$11` to `$13` (a material id, the count the supply satchel holds of it,
-- the count it holds after) is written as a row of character_supply_satchel.
--
-- It changes only while the character is still held by the login that asks, that is while its
-- `session_epoch` ($3) is still the one that login was told (load_character.sql), only while the
-- character holds exactly `$5` of the currency (a missing row being 0), only when every stack
-- taken is the character's, at the location named, with the count it is held with and at least
-- the count taken, and only while the satchel holds the count named for each material;
-- otherwise it changes nothing and returns no row. The row it returns holds the most charges of
-- the stacks taken, 0 when none is.
--
-- The statement runs after lock_character_for_save.sql in one transaction.
with taken as (
  select take.item_guid, take.location, take.held_count, take.taken_count
  from unnest($7::bigint[], $8::int[], $9::int[], $10::int[])
    as take (item_guid, location, held_count, taken_count)
),
satchel_changes as (
  select change.material_id, change.held_count, change.new_count
  from unnest($11::int[], $12::int[], $13::int[])
    as change (material_id, held_count, new_count)
),
matched as (
  select held.item_guid, held.charges
  from taken
  join character_item as held on held.item_guid = taken.item_guid
  where held.character_id = $1
    and held.location = taken.location
    and held.stack_count = taken.held_count
    and taken.taken_count >= 1
    and taken.taken_count <= taken.held_count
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
    and (select count(*) from matched) = (select count(*) from taken)
    and not exists (
      select 1
      from satchel_changes
      where coalesce((
        select held.count
        from character_supply_satchel as held
        where held.character_id = $1
          and held.material_id = satchel_changes.material_id
      ), 0) <> satchel_changes.held_count
    )
),
removed as (
  delete from character_item as held
  using taken
  where held.item_guid = taken.item_guid
    and held.character_id = $1
    and taken.taken_count = taken.held_count
    and exists (select 1 from allowed)
  returning held.item_guid
),
lowered as (
  update character_item as held
  set stack_count = taken.held_count - taken.taken_count
  from taken
  where held.item_guid = taken.item_guid
    and held.character_id = $1
    and taken.taken_count < taken.held_count
    and exists (select 1 from allowed)
  returning held.item_guid
),
satchel as (
  insert into character_supply_satchel (character_id, material_id, count)
  select $1, satchel_changes.material_id, satchel_changes.new_count
  from satchel_changes
  where exists (select 1 from allowed)
  on conflict (character_id, material_id) do update
    set count = excluded.count
  returning material_id
),
purse as (
  insert into character_currency (character_id, currency_type_id, amount)
  select allowed.character_id, $4, $6
  from allowed
  on conflict (character_id, currency_type_id) do update
    set amount = excluded.amount
  returning amount
)
select coalesce((select max(charges) from matched), 0)::int as charges
from allowed;
