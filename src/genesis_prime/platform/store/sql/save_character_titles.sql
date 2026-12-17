-- One title stored for a character: the character `$1` of the account `$2` gets the title `$4`, received at `$5` (unix seconds),
-- unless it owns it already. It changes only while the character is still held by the login that
-- asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql). A row that exists stays as it is, so a title saved again stores
-- nothing and a revoked row stays revoked. A refusing check of the table
-- (character_title_id_fits_14_bits) raises, which rolls the transaction back.
-- The account's id is in the statement, as for a load.
-- The row it returns says how many characters the statement found (`held`, 0 or 1) and how
-- many rows it stored (`stored`, 0 or 1): held 0 is a character another login holds, held 1
-- and stored 0 a title the character already owns.
--
-- The statement runs after lock_character_for_save.sql in one transaction, so it waits for
-- a login that is raising the epoch and then reads the epoch that login stored.
with allowed as (
  select character.character_id
  from character
  where character.character_id = $1
    and character.account_id = $2
    and character.session_epoch = $3
),
written as (
  insert into character_title (character_id, title_id, received_unix_seconds)
  select allowed.character_id, $4::int, $5::bigint
  from allowed
  on conflict (character_id, title_id) do nothing
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from written)::int as stored;
