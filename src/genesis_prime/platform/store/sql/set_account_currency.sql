-- An account currency set to a total, in one statement: the amount the account `$2` holds of
-- the account currency type `$4` is set to `$6` (its row is made when the account holds none;
-- the total may be lower than the one held). It changes only while the character `$1` of the
-- account is still held by the login that asks, that is while its `session_epoch` ($3) is still
-- the one that login was told (load_character.sql), and only while the account holds exactly
-- `$5` of that currency (the total the login holds, a missing row being 0); otherwise it
-- changes nothing and returns no row. The account's id is in the statement, as for a load.
-- The row it returns holds the amount after the change.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch and then reads the epoch that login stored. That lock is the
-- character's, and the total is the account's, shared by its other characters, whose own
-- statements do not wait for this one: the update's own condition on the amount, which a
-- concurrent change of the row makes false, keeps a total another character's session saved
-- meanwhile (turn-in's add_account_currency.sql) from being overwritten with one that was set
-- from the older amount.
with allowed as (
  select character.account_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.amount
      from account_currency as held
      where held.account_id = character.account_id
        and held.account_currency_type_id = $4
    ), 0) = $5
)
insert into account_currency (account_id, account_currency_type_id, amount)
select allowed.account_id, $4, $6
from allowed
on conflict (account_id, account_currency_type_id) do update
  set amount = excluded.amount
  where account_currency.amount = $5
returning amount;
