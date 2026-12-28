-- A line of the log `$2` of the guild `$1`, of the kind `$3` (0 in, 1 out), by the character
-- `$4`, of `$5` credits, or of `$5` of the item whose Item2 is `$6` (0 for money). The log keeps
-- its newest 200 lines: the delete reads the log as it was before the insert, so it keeps 199 of
-- them. It returns the line's id.
with trimmed as (
  delete from "character".guild_bank_log
  where entry_id in (
    select entry_id
    from "character".guild_bank_log
    where guild_id = $1 and log = $2
    order by entry_id desc
    offset 199
  )
)
insert into "character".guild_bank_log (guild_id, log, kind, character_id, amount, item2_id)
values ($1, $2, $3, $4, $5, $6)
returning entry_id;
