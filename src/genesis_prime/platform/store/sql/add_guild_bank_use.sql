-- Adds `$3` credits to what the character `$2` has taken from the bank of the guild `$1` today
-- (UTC): a count of another day starts again at 0, and a count stops at the largest bigint. It
-- returns the day's counts.
insert into "character".guild_bank_use (guild_id, character_id, day, money_taken)
values ($1, $2, (now() at time zone 'utc')::date, $3)
on conflict (guild_id, character_id) do update set
  day = excluded.day,
  money_taken = case
    when guild_bank_use.day = excluded.day then
      least(guild_bank_use.money_taken::numeric + excluded.money_taken, 9223372036854775807)::bigint
    else excluded.money_taken
  end,
  repair_spent = case
    when guild_bank_use.day = excluded.day then guild_bank_use.repair_spent
    else 0
  end,
  items_taken = case
    when guild_bank_use.day = excluded.day then guild_bank_use.items_taken
    else '{0,0,0,0,0}'
  end
returning money_taken, repair_spent, items_taken;
