-- Stores the labels `$4`, their values `$5` and the bone values `$6` as the look of the character
-- `$1` of the account `$2`, with the race `$12` and the sex `$13` when `$11` says it takes another
-- body, and pays for it, all or none, in one statement. `$7` says what pays: 0 nothing, 1 the
-- character's currency type `$8`, 2 the account's account currency type `$8`; the payment lowers
-- the amount from `$9` to `$10`.
--
-- It changes only while the character is still held by the login that asks (`session_epoch` $3)
-- and, when something pays, only while the amount held is exactly `$9`; otherwise it changes
-- nothing and returns no row. The statement runs after lock_character_for_save.sql in one
-- transaction, and the account's tokens are debited on their own amount, as save_costume.sql's.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
spent as (
  update character_currency as held
  set amount = $10::bigint
  from allowed
  where $7::int = 1
    and held.character_id = allowed.character_id
    and held.currency_type_id = $8
    and held.amount = $9::bigint
  returning held.amount
),
tokens as (
  update account_currency as held
  set amount = $10::bigint
  from allowed
  where $7::int = 2
    and held.account_id = $2
    and held.account_currency_type_id = $8
    and held.amount = $9::bigint
  returning held.amount
)
update character
set look_labels = $4::bigint[], look_values = $5::bigint[], bones = $6::bigint[],
  race_id = case when $11::boolean then $12::int::smallint else race_id end,
  gender = case when $11::boolean then $13::int::smallint else gender end
from allowed
where character.character_id = allowed.character_id
  and (
    $7::int = 0
    or exists (select 1 from spent)
    or exists (select 1 from tokens)
  )
returning character.character_id;
