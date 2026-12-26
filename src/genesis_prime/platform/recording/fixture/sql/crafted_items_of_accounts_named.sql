-- The crafted_item rows of the items `items_of_characters_of_accounts_named.sql` lists, in the
-- order of their guids, with every column: what a crafted item keeps beside its row.
select
  item_guid,
  core_item2_id,
  property_ids,
  charges,
  charge_step,
  split,
  crafter_character_id
from crafted_item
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
