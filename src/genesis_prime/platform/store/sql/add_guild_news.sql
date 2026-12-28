-- Adds one line of the kind `$2` to the news of the guild `$1`, and drops what is older than
-- its newest 200, the new one among them.
with trimmed as (
  delete from "character".guild_news
  where entry_id in (
    select entry_id from "character".guild_news
    where guild_id = $1
    order by entry_id desc
    offset 199
  )
)
insert into "character".guild_news (guild_id, kind, character_id, value_1, value_2)
values ($1, $2, $3, $4, $5)
returning entry_id, (extract(epoch from at) * 1000)::bigint as at_ms;
