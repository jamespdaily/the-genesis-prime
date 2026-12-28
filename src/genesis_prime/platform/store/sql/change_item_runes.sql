-- A change of an item's runes, all or none, in one statement. Each stack of the lists `$9` to
-- `$12` at the same position (an item's guid, the location it is held at, the count it is held
-- with, the count taken) that is taken whole (the count taken is the count held) is deleted,
-- and each taken in part is lowered by the count taken. The bits `$6` are set in the flags byte
-- of the item `$4`, and its item_runes row holds the slot word `$7` and the runes `$8`. A `$16`
-- above 0 is taken off the amount the character holds of the currency type `$14`. The lists
-- `$17` to `$23` at the same position, empty or of one rune that comes out of a slot (its
-- Item2, location, bag index, count, random-stat word, charges and flags byte), are inserted as
-- a new item, whose id is returned, 0 with none.
--
-- It changes only while the character `$1` of the account `$2` is still held by the login that
-- asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql), only while the item is the character's at the location `$5` and its
-- item_runes row holds the slot word `$24` and the runes `$13` (0 and an empty list for an
-- item with no row; a reroll changes the word and leaves the runes), and only when
-- every stack taken is the character's, at the location named, which is the inventory (1), with
-- the count it is held with and at least the count taken, and, for a cost above 0, only while
-- the character holds exactly `$15` of the currency and at least the cost; otherwise it changes
-- nothing and returns no row. Runes that a check of the table refuses, or a new item at a
-- place that holds one, break the statement and it changes nothing. The statement runs after
-- lock_character_for_save.sql in one transaction, so it waits for a login that is raising the
-- epoch and then reads the epoch that login stored.
with taken as (
  select take.item_guid, take.location, take.held_count, take.taken_count
  from unnest($9::bigint[], $10::int[], $11::int[], $12::int[])
    as take (item_guid, location, held_count, taken_count)
),
allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and exists (
      select 1
      from character_item as host
      where host.item_guid = $4
        and host.character_id = $1
        and host.location = $5
    )
    and coalesce(
      (select kept.slot_word from item_runes as kept where kept.item_guid = $4),
      0
    ) = $24::int
    and coalesce(
      (select kept.rune_item_ids from item_runes as kept where kept.item_guid = $4),
      '{}'
    ) = $13::int[]
    and (
      select count(*)
      from taken
      join character_item as held on held.item_guid = taken.item_guid
      where held.character_id = $1
        and held.location = taken.location
        and held.location = 1
        and held.stack_count = taken.held_count
        and taken.taken_count >= 1
        and taken.taken_count <= taken.held_count
    ) = (select count(*) from taken)
    and (
      $16::bigint = 0
      or (
        coalesce((
          select held.amount
          from character_currency as held
          where held.character_id = character.character_id
            and held.currency_type_id = $14
        ), 0) = $15
        and $16 > 0
        and $15 >= $16
      )
    )
),
spent as (
  update character_currency as held
  set amount = held.amount - $16
  where held.character_id = $1
    and held.currency_type_id = $14
    and $16 > 0
    and exists (select 1 from allowed)
  returning held.amount
),
made as (
  insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats, charges, item_flags)
  select $1, new_item.item2_id, new_item.location::smallint, new_item.bag_index, new_item.stack_count, new_item.random_stats, new_item.charges, new_item.item_flags::smallint
  from unnest($17::int[], $18::int[], $19::int[], $20::int[], $21::bigint[], $22::int[], $23::int[])
    as new_item (item2_id, location, bag_index, stack_count, random_stats, charges, item_flags)
  where exists (select 1 from allowed)
  returning item_guid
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
flagged as (
  update character_item as host
  set item_flags = (host.item_flags | $6::int)::smallint
  where host.item_guid = $4
    and host.character_id = $1
    and exists (select 1 from allowed)
  returning host.item_guid
),
stored as (
  insert into item_runes (item_guid, slot_word, rune_item_ids)
  select flagged.item_guid, $7, $8::int[]
  from flagged
  on conflict (item_guid) do update
    set slot_word = excluded.slot_word, rune_item_ids = excluded.rune_item_ids
  returning item_guid
)
select allowed.character_id, coalesce(made.item_guid, 0) as made_guid
from allowed
left join made on true;
