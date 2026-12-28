-- Takes `$3` off the stack of the item `$2` in the bank of the guild `$1`. The row goes when
-- `$3` is all of it. It returns no row, and changes nothing, when the bank does not hold the
-- item or it holds fewer than `$3`.
with removed as (
  delete from "character".guild_bank_item
  where guild_id = $1 and item_guid = $2 and stack_count = $3
  returning item_guid
),
lowered as (
  update "character".guild_bank_item
  set stack_count = stack_count - $3
  where guild_id = $1 and item_guid = $2 and stack_count > $3
  returning item_guid
)
select item_guid from removed
union all
select item_guid from lowered;
