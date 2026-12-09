-- A path unlocked and paid for, in one statement: the character `$1` of the account `$2`
-- changes its unlocked paths from `$4` to `$5` and the account's total of the account currency
-- type `$6` is lowered from `$7` to `$8`, both or neither. It changes nothing and returns no
-- row unless the character is still held by the login that asks (its `session_epoch` is still
-- the `$3` that login was told, load_character.sql), the character holds exactly the mask `$4`,
-- the account has a row for the currency that holds exactly `$7` (a missing row reads as 0,
-- which no cost can be paid from, so none is made), and `$8` is from 0 to `$7`. The account's
-- id is in the statement, as for a load. The row it returns holds the total after the debit.
--
-- The mask's update takes its rows from the debit's, and the debit takes its row from the
-- character's conditions, so one cannot happen without the other. A mask the character table's
-- checks refuse (from 0 to 15, holding the active path's bit; migration 0077) fails the
-- statement, which rolls the debit back with it.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch and then reads the epoch that login stored. That lock is the
-- character's, and the total is the account's, shared by its other characters, whose own
-- statements do not wait for this one: the debit's own condition on the amount, which a
-- concurrent change of the row makes false once it commits (the update tests the row again in
-- READ COMMITTED), keeps a second character's unlock from spending the same tokens and a
-- total another session saved meanwhile (a turn-in's add_account_currency.sql) from being
-- overwritten with one worked out from the older amount.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and character.unlocked_paths = $4
    and $8::bigint between 0 and $7::bigint
),
debited as (
  update account_currency
  set amount = $8::bigint
  from allowed
  where account_currency.account_id = $2
    and account_currency.account_currency_type_id = $6
    and account_currency.amount = $7::bigint
  returning account_currency.amount
),
unlocked as (
  update character
  set unlocked_paths = $5
  from debited
  where character.character_id = $1
  returning character.character_id
)
select debited.amount
from debited, unlocked;
