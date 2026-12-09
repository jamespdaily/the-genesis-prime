-- A path changed with the cooldown skipped for a fee, in one statement: the character `$1` of
-- the account `$2` changes its active path from `$4` to `$5` and the time of its last change
-- from `$7` (-1 for never) to `$8`, and the account's total of the account currency type `$9`
-- is lowered from `$10` to `$11`, all or none. It changes nothing and returns no row unless
-- the character is still held by the login that asks (its `session_epoch` is still the `$3`
-- that login was told, load_character.sql), the character holds exactly the path `$4`, the
-- mask `$6` and the time `$7`, the account has a row for the currency that holds exactly `$10`
-- (a missing row reads as 0, which no fee can be paid from, so none is made), `$11` is `$10`
-- less the fee `$12`, and `$11` is not below 0. The account's id is in the statement, as for a
-- load. The row it returns holds the total after the debit.
--
-- The path's update takes its rows from the debit's, and the debit takes its row from the
-- character's conditions, so one cannot happen without the other. A value the character
-- table's checks refuse (a mask without the new path's bit, migration 0077, or a negative
-- time, migration 0078) fails the statement, which rolls the debit back with it. The mask is
-- only read: a change of the path never changes the paths held.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for a
-- login that is raising the epoch and then reads the epoch that login stored. The total is the
-- account's, shared by its other characters, whose own statements do not wait for this one:
-- the debit's own condition on the amount keeps a second character's spend from using the same
-- tokens, as unlock_path.sql's does.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and character.path = $4
    and character.unlocked_paths = $6
    and character.path_changed_at is not distinct from nullif($7::bigint, -1)
    and $11::bigint = $10::bigint - $12::bigint
    and $11::bigint >= 0
),
debited as (
  update account_currency
  set amount = $11::bigint
  from allowed
  where account_currency.account_id = $2
    and account_currency.account_currency_type_id = $9
    and account_currency.amount = $10::bigint
  returning account_currency.amount
),
changed as (
  update character
  set path = $5, path_changed_at = $8::bigint
  from debited
  where character.character_id = $1
  returning character.character_id
)
select debited.amount
from debited, changed;
