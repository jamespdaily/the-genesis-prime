-- Counts one withdrawal from the tab `$3` (0 to 4) of the guild `$1` by the character `$2`
-- today (UTC): a count of another day starts again at 0. It returns the day's counts.
insert into "character".guild_bank_use as used (guild_id, character_id, day, items_taken)
values ($1, $2, (now() at time zone 'utc')::date, array[
  ($3 = 0)::int, ($3 = 1)::int, ($3 = 2)::int, ($3 = 3)::int, ($3 = 4)::int])
on conflict (guild_id, character_id) do update set
  day = excluded.day,
  money_taken = case when used.day = excluded.day then used.money_taken else 0 end,
  repair_spent = case when used.day = excluded.day then used.repair_spent else 0 end,
  items_taken = case
    when used.day = excluded.day then array[
      used.items_taken[1] + excluded.items_taken[1], used.items_taken[2] + excluded.items_taken[2],
      used.items_taken[3] + excluded.items_taken[3], used.items_taken[4] + excluded.items_taken[4],
      used.items_taken[5] + excluded.items_taken[5]]
    else excluded.items_taken
  end
returning money_taken, repair_spent, items_taken;
