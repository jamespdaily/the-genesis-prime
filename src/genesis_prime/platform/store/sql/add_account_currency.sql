-- Adds to the totals an account `$1` holds of its account currencies: for the type at each
-- position of the list `$2` (an AccountCurrencyType id) the amount at the same position of the
-- list `$3` is added to the account's total, which is made at that amount when the account has
-- no row. It returns one row for each type, the type with the total after the add, in
-- ascending type order. A type may be in the list once: the rule adds the rows of one currency
-- into one change.
--
-- The rows are written in ascending type order, so the account's row locks are taken in that
-- order and two transactions of one account that add to several currencies (two characters
-- of the account turning in at once, each through its own store worker) cannot wait on each
-- other in a circle. The amount is added to the total the table holds, not set from a total the
-- login read, so a total another login of the account saved in between is part of the answer.
--
-- The statement runs after lock_character_for_save.sql, save_place.sql and
-- turn_in_rewards.sql have each returned a row, in the same transaction, so a refused, stale
-- or repeated turn-in never reaches it. A type the table's checks refuse (0 or less) or a
-- total past the 64-bit range makes the statement fail, which rolls the whole turn-in back.
insert into account_currency (account_id, account_currency_type_id, amount)
select $1::bigint, change.account_currency_type_id, change.amount
from unnest($2::int[], $3::bigint[])
  as change (account_currency_type_id, amount)
order by change.account_currency_type_id
on conflict (account_id, account_currency_type_id) do update
  set amount = account_currency.amount + excluded.amount
returning
  account_currency_type_id::int as account_currency_type_id,
  amount;
