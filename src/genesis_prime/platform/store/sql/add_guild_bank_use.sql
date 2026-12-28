-- Adds what the character `$2` has taken from the bank of the guild `$1` today (UTC): `$3`
-- credits, `$4` the withdrawals of each of the five tabs and `$5` credits the bank spent on its
-- repairs. A count of another day starts again at 0, and the money's and the repairs' stop at the
-- largest bigint. It returns the day's counts.
insert into "character".guild_bank_use as used (guild_id, character_id, day, money_taken,
  items_taken, repair_spent)
values ($1, $2, (now() at time zone 'utc')::date, $3, $4::int[], $5)
on conflict (guild_id, character_id) do update set
  day = excluded.day,
  money_taken = case
    when used.day = excluded.day then
      least(used.money_taken::numeric + excluded.money_taken, 9223372036854775807)::bigint
    else excluded.money_taken
  end,
  repair_spent = case
    when used.day = excluded.day then
      least(used.repair_spent::numeric + excluded.repair_spent, 9223372036854775807)::bigint
    else excluded.repair_spent
  end,
  items_taken = case
    when used.day = excluded.day then array[
      used.items_taken[1] + excluded.items_taken[1], used.items_taken[2] + excluded.items_taken[2],
      used.items_taken[3] + excluded.items_taken[3], used.items_taken[4] + excluded.items_taken[4],
      used.items_taken[5] + excluded.items_taken[5]]
    else excluded.items_taken
  end
returning money_taken, repair_spent, items_taken;
