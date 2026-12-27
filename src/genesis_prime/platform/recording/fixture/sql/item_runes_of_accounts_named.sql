-- The item_runes rows of the items `items_of_characters_of_accounts_named.sql` lists, in the
-- order of their guids, with every column: the runes a filled item keeps beside its row.
select
  item_guid,
  slot_word,
  rune_item_ids
from item_runes
where item_guid in (
  select item_guid
  from character_item
  where character_id in (
    select character_id
    from character
    where account_id in (
      select account_id from account where login_name = any($1)
    )
  )
)
order by item_guid;
