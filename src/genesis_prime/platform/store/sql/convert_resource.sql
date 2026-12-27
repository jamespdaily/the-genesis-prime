-- A resource conversion, all or none, in one statement: what the character `$1` of the account
-- `$2` gives up and what the conversion makes. Each stack of the lists `$4` to `$7` at the same
-- position (an item's guid, the location it is held at, which is the bags, the count it is held
-- with, the count taken) that is taken whole is deleted, and each taken in part is lowered by the count taken.
-- Each material of the lists `$8` to `$10` (a material id, the count the supply satchel holds of
-- it, the count it holds after) is written as a row of character_supply_satchel. Each stack of
-- the lists `$11` to `$14` (an item's guid, its Item2, the count it is held with, the count it
-- holds after) is raised, and a stack is inserted for each position of the lists `$15` to `$22`
-- (an Item2, a location, a bag index, a count, the item's random-stat word, its charges, its
-- flags byte and the Unix milliseconds it runs out, -1 for never). Each currency of the lists
-- `$23` to `$25` (a currency type, the amount held, the amount after) is written as a row of
-- character_currency. Each account currency of the lists `$26` to `$28` (likewise) is set in
-- account_currency. Each faction of the lists `$29` to `$32` (a Faction2 id, whether a standing
-- is held, the standing held, the standing after) is written as a row of character_reputation.
--
-- It changes only while the character is still held by the login that asks, that is while its
-- `session_epoch` ($3) is still the one that login was told (load_character.sql), and only while
-- every holding named is as sent: each stack taken is the character's, at the location named,
-- with the count it is held with; the satchel holds the count named for each material (no row is
-- 0); each stack to raise is the character's, of its Item2, with the count it is held with; each
-- currency and account currency holds the amount named (no row is 0); and each faction holds the
-- standing named, or no row when none is named. Otherwise it returns no row. A count or an
-- amount that a check of the tables refuses, and a place that holds an item after the
-- statement's changes, break the statement's end and it changes nothing.
--
-- The rows it returns are one for each stack made, in the order of their guids; one row with no
-- stack when none is made. It returns no row too when an account currency changed between the
-- check and its write, so the statement runs after lock_character_for_save.sql and
-- lock_account_no_key.sql in one transaction that is rolled back when it returns no row.
with taken as (
  select take.item_guid, take.location, take.held_count, take.taken_count
  from unnest($4::bigint[], $5::int[], $6::int[], $7::int[])
    as take (item_guid, location, held_count, taken_count)
),
satchel_changes as (
  select change.material_id, change.held_count, change.new_count
  from unnest($8::int[], $9::int[], $10::int[])
    as change (material_id, held_count, new_count)
),
grown as (
  select grow.item_guid, grow.item2_id, grow.held_count, grow.new_count
  from unnest($11::bigint[], $12::int[], $13::int[], $14::int[])
    as grow (item_guid, item2_id, held_count, new_count)
),
currency_changes as (
  select change.currency_type_id, change.held, change.after
  from unnest($23::int[], $24::bigint[], $25::bigint[])
    as change (currency_type_id, held, after)
),
account_changes as (
  select change.account_currency_type_id, change.held, change.after
  from unnest($26::int[], $27::bigint[], $28::bigint[])
    as change (account_currency_type_id, held, after)
),
reputation_changes as (
  select change.faction2_id, change.has_held, change.held, change.after
  from unnest($29::int[], $30::boolean[], $31::real[], $32::real[])
    as change (faction2_id, has_held, held, after)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and (
      select count(*)
      from taken
      join character_item as held on held.item_guid = taken.item_guid
      where held.character_id = $1
        and held.location = 1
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
    and not exists (
      select 1
      from currency_changes
      where coalesce((
        select held.amount
        from character_currency as held
        where held.character_id = $1
          and held.currency_type_id = currency_changes.currency_type_id
      ), 0) <> currency_changes.held
    )
    and not exists (
      select 1
      from account_changes
      where coalesce((
        select held.amount
        from account_currency as held
        where held.account_id = $2
          and held.account_currency_type_id = account_changes.account_currency_type_id
      ), 0) <> account_changes.held
    )
    and not exists (
      select 1
      from reputation_changes
      left join character_reputation as held
        on held.character_id = $1
        and held.faction2_id = reputation_changes.faction2_id
      where case
        when reputation_changes.has_held then held.value is distinct from reputation_changes.held
        else held.value is not null
      end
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
raised as (
  update character_item as held
  set stack_count = grown.new_count
  from grown
  where held.item_guid = grown.item_guid
    and held.character_id = $1
    and exists (select 1 from allowed)
  returning held.item_guid
),
paid as (
  insert into character_currency (character_id, currency_type_id, amount)
  select $1, currency_changes.currency_type_id, currency_changes.after
  from currency_changes
  where exists (select 1 from allowed)
  on conflict (character_id, currency_type_id) do update
    set amount = excluded.amount
  returning currency_type_id
),
debited as (
  update account_currency as held
  set amount = account_changes.after
  from account_changes
  where held.account_id = $2
    and held.account_currency_type_id = account_changes.account_currency_type_id
    and held.amount = account_changes.held
    and exists (select 1 from allowed)
  returning held.account_currency_type_id
),
gained as (
  insert into character_reputation (character_id, faction2_id, value)
  select $1, reputation_changes.faction2_id, reputation_changes.after
  from reputation_changes
  where exists (select 1 from allowed)
  on conflict (character_id, faction2_id) do update
    set value = excluded.value
  returning faction2_id
),
made as (
  insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms)
  select $1, new_stack.item2_id, new_stack.location::smallint, new_stack.bag_index, new_stack.stack_count, new_stack.random_stats, new_stack.charges, new_stack.item_flags::smallint, nullif(new_stack.expires_at_unix_ms, -1)
  from unnest($15::int[], $16::int[], $17::int[], $18::int[], $19::bigint[], $20::int[], $21::int[], $22::bigint[])
    with ordinality as new_stack (item2_id, location, bag_index, stack_count, random_stats, charges, item_flags, expires_at_unix_ms, position)
  where exists (select 1 from allowed)
  order by new_stack.position
  returning item_guid, item2_id, location::int as location, bag_index, stack_count, random_stats, charges, item_flags::int as item_flags, expires_at_unix_ms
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
  made.expires_at_unix_ms
from allowed
left join made on true
where (select count(*) from debited) = (select count(*) from account_changes)
order by made.item_guid;
