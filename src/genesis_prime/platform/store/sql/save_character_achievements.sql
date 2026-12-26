-- The achievement entries of one character stored, in one statement: the character `$1` of the
-- account `$2` gets the entries whose achievement ids are `$4`, first words `$5`, second words
-- `$6` and completion times `$7` (four lists of one length, entry i being the i-th of each). It
-- changes only while the character is still held by the login that asks, that is while its
-- `session_epoch` ($3) is still the one that login was told (load_character.sql). An entry
-- replaces the row of its achievement whole, with two exceptions that leave the row as it is: a
-- row that already holds its two words and its completion time, so a retry stores nothing the
-- second time, and a complete row (a completion time over 0) under an entry that is not
-- complete, so an entry worked out without the row (the answer of its save was lost) takes no
-- achievement away. A refusing check
-- of the table (character_achievement_id_is_positive, character_achievement_word_a_in_range,
-- character_achievement_word_b_in_range, character_achievement_completed_filetime_is_not_negative)
-- raises, which rolls the whole transaction back: every entry of a save is stored or none is.
-- The account's id is in the statement, as for a load.
-- The row it returns says how many characters the statement found (`held`, 0 or 1) and how
-- many rows it stored (`stored`, 0 up to the number of entries): held 0 is a character another
-- login holds, held 1 and stored 0 entries that change no row.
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
  insert into character_achievement as held
    (character_id, achievement_id, word_a, word_b, completed_filetime)
  select allowed.character_id, entry.achievement_id, entry.word_a, entry.word_b,
    entry.completed_filetime
  from allowed,
    unnest($4::int[], $5::bigint[], $6::bigint[], $7::bigint[])
      as entry (achievement_id, word_a, word_b, completed_filetime)
  on conflict (character_id, achievement_id) do update
    set word_a = excluded.word_a,
        word_b = excluded.word_b,
        completed_filetime = excluded.completed_filetime
    where (held.completed_filetime = 0 or excluded.completed_filetime <> 0)
      and (held.word_a, held.word_b, held.completed_filetime)
      is distinct from (excluded.word_a, excluded.word_b, excluded.completed_filetime)
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  (select count(*) from written)::int as stored;
