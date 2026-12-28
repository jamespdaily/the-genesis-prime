-- The lines of the log `$2` of the guild `$1`, the newest first. A line whose character is
-- deleted is left out: the client opens no log that has a line whose name it cannot get.
select
  line.entry_id,
  line.kind,
  line.character_id,
  line.item2_id,
  line.amount,
  (extract(epoch from line.at) * 1000)::bigint as at_ms
from "character".guild_bank_log as line
join "character"."character" as made_by on made_by.character_id = line.character_id
where line.guild_id = $1 and line.log = $2
order by line.entry_id desc
limit 200;
