-- The unlock of an item's look, all or none, in one statement: a `$9` above 0 is taken off the
-- amount the character holds of the currency type `$7`, the bits `$6` are set in the flags byte of
-- the item `$4`, and the look of its Item2 `$5` is added to the account `$2`'s.
--
-- It changes only while the character `$1` of the account `$2` is still held by the login that
-- asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql), only while the item is the character's, of that Item2, at the location
-- `$10` and the bag index `$11`, and, for a cost above 0, only while the character holds exactly
-- `$8` of the currency and at least the cost; otherwise it changes nothing and returns no row. A
-- look the account holds already breaks the statement, which then pays nothing. The statement runs
-- after lock_character_for_save.sql in one transaction, so it waits for a login that is raising
-- the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and exists (
      select 1
      from character_item as held
      where held.item_guid = $4
        and held.character_id = $1
        and held.item2_id = $5
        and held.location = $10
        and held.bag_index = $11
    )
    and (
      $9::bigint = 0
      or (
        coalesce((
          select held.amount
          from character_currency as held
          where held.character_id = character.character_id
            and held.currency_type_id = $7
        ), 0) = $8
        and $9 > 0
        and $8 >= $9
      )
    )
),
spent as (
  update character_currency as held
  set amount = held.amount - $9
  where held.character_id = $1
    and held.currency_type_id = $7
    and $9 > 0
    and exists (select 1 from allowed)
  returning held.amount
),
flagged as (
  update character_item as held
  set item_flags = (held.item_flags | $6::int)::smallint
  where held.item_guid = $4
    and held.character_id = $1
    and exists (select 1 from allowed)
  returning held.item_guid
)
insert into account_costume_item (account_id, item2_id)
select $2, $5 from allowed
returning item2_id;
