-- A plain mail sent, all or none, in one statement: the character `$1` of the account `$2`
-- lowers the amount it holds of the currency type `$4` by the cost `$6` and one mail row is
-- inserted for the character `$7` with the sender `$1`, the subject `$8` and the body `$9`,
-- due `$10` seconds after it is sent. It changes only while the character is still held by the
-- login that asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql), only while the character holds exactly `$5` of that currency (the total
-- the login holds) and at least `$6`; otherwise it changes nothing. A character with no row for
-- the currency holds 0 of it, so it passes only at a `$6` of 0, and then the statement makes the
-- row at 0. The account's id is in the statement, as for a load. A refusing check or foreign key
-- of the table (character_mail_recipient_exists, character_mail_subject_fits,
-- character_mail_body_fits) raises, which rolls the transaction back, so the cost is not taken
-- when the mail is not stored.
-- The row it returns says whether the statement found the character held with the credits
-- (`held`, 0 or 1), the mail's id and the amount the character holds after the cost. They are 0,
-- 0 and 0 when it is not held.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
    and coalesce((
      select held.amount
      from character_currency as held
      where held.character_id = character.character_id
        and held.currency_type_id = $4
    ), 0) = $5
    and $6 >= 0
    and $5 >= $6
),
spent as (
  insert into character_currency (character_id, currency_type_id, amount)
  select allowed.character_id, $4, 0
  from allowed
  on conflict (character_id, currency_type_id) do update
    set amount = character_currency.amount - $6
  returning amount
),
made as (
  insert into character_mail (recipient_id, sender_id, subject, body, deliver_at)
  select $7, allowed.character_id, $8, $9, now() + ($10::int * interval '1 second')
  from allowed
  returning mail_id
)
select
  (select count(*) from allowed)::int as held,
  coalesce((select mail_id from made), 0)::bigint as mail_id,
  coalesce((select amount from spent), 0)::bigint as amount;
