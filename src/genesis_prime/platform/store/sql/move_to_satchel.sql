-- A move of `$8` items of the stack `$4` of the character `$1` of the account `$2` into the
-- supply satchel, all or none, in one statement: the stack's count is lowered by `$8` (the row is
-- deleted when none is left), and the satchel's count of the material `$9` is set to `$11`
-- (the row is made when the satchel held none). It changes only while the character is still held
-- by the login that asks, that is while its `session_epoch` ($3) is still the one that login
-- was told (load_character.sql), only while the stack is as the request holds it, at the place
-- `$5` and `$6` with the count `$7`, only while `$8` is at least 1 and at most `$7`, and only
-- while the satchel holds exactly `$10` of the material (no row is 0); otherwise it changes
-- nothing and returns no row. A count or a material the satchel table's checks refuse breaks
-- them at the statement's end and the statement changes nothing. The account's id is in the
-- statement, as for a load. The row it returns is the stack moved from.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select item.item_guid
  from character_item as item
  join character on character.character_id = item.character_id
  where item.item_guid = $4
    and item.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and item.location = $5
    and item.bag_index = $6
    and item.stack_count = $7
    and $8 >= 1
    and $8 <= $7
    and coalesce((
      select held.count
      from character_supply_satchel as held
      where held.character_id = $1
        and held.material_id = $9
    ), 0) = $10
),
lowered as (
  update character_item as item
  set stack_count = item.stack_count - $8
  from allowed
  where item.item_guid = allowed.item_guid
    and $7 > $8
  returning item.item_guid
),
deleted as (
  delete from character_item as item
  using allowed
  where item.item_guid = allowed.item_guid
    and $7 = $8
  returning item.item_guid
),
satchel as (
  insert into character_supply_satchel (character_id, material_id, count)
  select $1, $9, $11
  from allowed
  on conflict (character_id, material_id) do update
    set count = excluded.count
  returning material_id
)
select allowed.item_guid
from allowed
join satchel on true;
