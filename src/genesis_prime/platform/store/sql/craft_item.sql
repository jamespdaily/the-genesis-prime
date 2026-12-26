-- A craft, all or none, in one statement: the materials the character `$1` of the account `$2`
-- gives up, the items the craft makes and the experience it earns. Each stack of the lists `$7`
-- to `$10` at the same position (an item's guid, the location it is held at, the count it is
-- held with, the count taken) that is taken whole (the count taken is the count held) is
-- deleted, and each taken in part is lowered by the count taken. Each material of the lists
-- `$11` to `$13` (a material id, each named once, the count the supply satchel holds of it, the
-- count it holds after) is written as a row of character_supply_satchel. Each stack of the lists
-- `$14` to `$17` (an item's guid, its Item2, the count it is held with, the count it holds
-- after) is raised, and a stack is inserted for each position of the lists `$18` to `$25` (an
-- Item2, a location, a bag index, a count, the item's random-stat word, its charges, its flags
-- byte and the Unix milliseconds it runs out, -1 for never). A crafted_item row is inserted for
-- the stack made at each place of the lists `$26` to `$33` (a location, a bag index, the power
-- core's Item2, five properties and five charges for each place one after the other in `$29` and
-- `$30`, what one click of charge was worth, the split and the maker). The experience of the
-- character's row for the tradeskill `$4` is set to `$6`.
--
-- It changes only while the character is still held by the login that asks, that is while its
-- `session_epoch` ($3) is still the one that login was told (load_character.sql), only while
-- the character's row for the tradeskill `$4` is active and holds exactly the experience `$5`,
-- only when every stack taken is the character's, at the location named, with the count it is
-- held with and at least the count taken, only while the satchel holds the count named for
-- each material (no row is 0), and only when each stack to raise is the character's, of its
-- Item2, with the count it is held with; otherwise it changes nothing and returns no row.
-- A count or an experience that a check of the tables refuses, and a place that holds an item
-- after the statement's changes (a place a taken stack frees is free), break the statement's
-- end and it changes nothing. Whether a stack may hold its new count is the Item2's
-- maxStackCount, which the rule checks.
--
-- The rows it returns are one for each stack made, each with its Item2, its word, charges,
-- flags byte, the moment it runs out and its crafted_item row, all NULL for a stack with none,
-- in the order of the lists; one row with no stack when none is made. The statement runs after lock_character_for_save.sql in one transaction, so it
-- waits for a login that is raising the epoch and then reads the epoch that login stored.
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
grown as (
  select grow.item_guid, grow.item2_id, grow.held_count, grow.new_count
  from unnest($14::bigint[], $15::int[], $16::int[], $17::int[])
    as grow (item_guid, item2_id, held_count, new_count)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and exists (
      select 1
      from character_tradeskill as held
      where held.character_id = $1
        and held.tradeskill_id = $4
        and held.active
        and held.experience = $5
    )
    and (
      select count(*)
      from taken
      join character_item as held on held.item_guid = taken.item_guid
      where held.character_id = $1
        and held.location = taken.location
        and held.stack_count = taken.held_count
        and taken.taken_count >= 1
        and taken.taken_count <= taken.held_count
    ) = (select count(*) from taken)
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
    and (
      select count(*)
      from grown
      join character_item as held on held.item_guid = grown.item_guid
      where held.character_id = $1
        and held.item2_id = grown.item2_id
        and held.stack_count = grown.held_count
    ) = (select count(*) from grown)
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
raised as (
  update character_item as held
  set stack_count = grown.new_count
  from grown
  where held.item_guid = grown.item_guid
    and held.character_id = $1
    and exists (select 1 from allowed)
  returning held.item_guid
),
earned as (
  update character_tradeskill as held
  set experience = $6
  where held.character_id = $1
    and held.tradeskill_id = $4
    and exists (select 1 from allowed)
  returning held.tradeskill_id
),
made as (
  insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms)
  select $1, new_stack.item2_id, new_stack.location::smallint, new_stack.bag_index, new_stack.stack_count, new_stack.random_stats, new_stack.charges, new_stack.item_flags::smallint, nullif(new_stack.expires_at_unix_ms, -1)
  from unnest($18::int[], $19::int[], $20::int[], $21::int[], $22::bigint[], $23::int[], $24::int[], $25::bigint[])
    with ordinality as new_stack (item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, position)
  where exists (select 1 from allowed)
  order by new_stack.position
  returning item_guid, item2_id, location::int as location, bag_index, stack_count, random_stats, charges, item_flags::int as item_flags, expires_at_unix_ms
),
kept as (
  insert into crafted_item (item_guid, core_item2_id, property_ids, charges, charge_step, split, crafter_character_id)
  select
    made.item_guid,
    craft.core_item2_id,
    ($29::int[])[craft.position::int * 5 - 4 : craft.position::int * 5],
    ($30::int[])[craft.position::int * 5 - 4 : craft.position::int * 5]::smallint[],
    craft.charge_step::smallint,
    craft.split::smallint,
    craft.crafter_character_id
  from unnest($26::int[], $27::int[], $28::int[], $31::int[], $32::int[], $33::bigint[])
    with ordinality as craft (location, bag_index, core_item2_id, charge_step, split, crafter_character_id, position)
  join made on made.location = craft.location and made.bag_index = craft.bag_index
  returning item_guid, core_item2_id, property_ids, charges, charge_step, split, crafter_character_id
)
select
  allowed.character_id,
  made.item_guid,
  made.item2_id,
  made.location,
  made.bag_index,
  made.stack_count,
  made.random_stats,
  made.charges,
  made.item_flags,
  made.expires_at_unix_ms,
  kept.core_item2_id,
  kept.property_ids,
  kept.charges as socket_charges,
  kept.charge_step,
  kept.split,
  kept.crafter_character_id
from allowed
left join made on true
left join kept on kept.item_guid = made.item_guid
order by made.item_guid;
