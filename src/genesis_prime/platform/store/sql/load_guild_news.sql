-- The newest 200 lines of the news of the guild `$1`, the newest first.
select
  entry_id,
  kind,
  character_id,
  value_1,
  value_2,
  (extract(epoch from at) * 1000)::bigint as at_ms
from "character".guild_news
where guild_id = $1
order by entry_id desc
limit 200;
