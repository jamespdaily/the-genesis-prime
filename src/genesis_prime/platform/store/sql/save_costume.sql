-- Stores the costume at the index `$4` of the character `$1` of the account `$2`, with the mask of
-- shown slots `$5`, the seven items `$6` and the seven packed dyes `$7`, over the one stored there,
-- and pays for its dyes, all or none, in one statement. `$8` says what pays: 0 nothing, 1 the
-- character's currency type `$9`, 2 the account's account currency type `$9`; the payment lowers
-- the amount from `$10` to `$11`.
--
-- It changes only while the character is still held by the login that asks (`session_epoch` $3)
-- and, when something pays, only while the amount held is exactly `$10`; otherwise it changes
-- nothing and returns no row. The statement runs after lock_character_for_save.sql in one
-- transaction. The account's tokens are shared by its other characters, whose statements do not
-- wait for this one: the debit's own condition on the amount keeps a second character's spend
-- from using the same tokens, as change_path_paid.sql's does.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
spent as (
  update character_currency as held
  set amount = $11::bigint
  from allowed
  where $8::int = 1
    and held.character_id = allowed.character_id
    and held.currency_type_id = $9
    and held.amount = $10::bigint
  returning held.amount
),
tokens as (
  update account_currency as held
  set amount = $11::bigint
  from allowed
  where $8::int = 2
    and held.account_id = $2
    and held.account_currency_type_id = $9
    and held.amount = $10::bigint
  returning held.amount
)
insert into character_costume (character_id, costume_index, shown_slots, item2_ids, dyes)
select allowed.character_id, $4::int::smallint, $5, $6::int[], $7::bigint[]
from allowed
where $8::int = 0
  or exists (select 1 from spent)
  or exists (select 1 from tokens)
on conflict (character_id, costume_index) do update
  set shown_slots = excluded.shown_slots,
    item2_ids = excluded.item2_ids,
    dyes = excluded.dyes
returning costume_index::int as costume_index;
