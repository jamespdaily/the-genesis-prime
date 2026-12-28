-- What the character `$2` took from the bank of the guild `$1` on the day of its count, and the
-- day (UTC) of this transaction, days counted from 1970-01-01. One row always: a character with
-- no count has the day -1 and nothing taken.
select
  (now() at time zone 'utc')::date - date '1970-01-01' as today,
  coalesce(used.day - date '1970-01-01', -1) as day,
  coalesce(used.money_taken, 0) as money_taken,
  coalesce(used.repair_spent, 0) as repair_spent,
  coalesce(used.items_taken, '{0,0,0,0,0}') as items_taken
from (select 1) as one
left join "character".guild_bank_use as used
  on used.guild_id = $1 and used.character_id = $2;
