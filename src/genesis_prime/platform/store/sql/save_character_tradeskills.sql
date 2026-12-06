-- The tradeskill entries of one character stored, in one statement: the character `$1` of the
-- account `$2` gets the entries whose tradeskill ids are `$4`, experiences `$5` and active
-- flags `$6` (three lists of one length, entry i being the i-th of each). It changes only while
-- the character is still held by the login that asks, that is while its `session_epoch` ($3)
-- is still the one that login was told (load_character.sql). An entry replaces the row of its
-- tradeskill whole, and a row that already holds its experience and flag is left as it is, so
-- a retry stores nothing the second time. A refusing check of the table
-- (character_tradeskill_id_is_positive, character_tradeskill_experience_in_range) raises, which
-- rolls the whole transaction back: every entry of a save is stored or none is. The account's id
-- is in the statement, as for a load.
-- The row it returns says how many characters the statement found (`held`, 0 or 1) and how
-- many rows it stored (`stored`, 0 up to the number of entries): held 0 is a character another
-- login holds, held 1 and stored 0 entries the rows already hold.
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
  insert into character_tradeskill as held (character_id, tradeskill_id, experience, active)
  select allowed.character_id, entry.tradeskill_id, entry.experience, entry.active
  from allowed,
    unnest($4::int[], $5::bigint[], $6::bool[]) as entry (tradeskill_id, experience, active)
  on conflict (character_id, tradeskill_id) do update
    set experience = excluded.experience,
        active = excluded.active
    where (held.experience, held.active) is distinct from (excluded.experience, excluded.active)
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from written)::int as stored;
