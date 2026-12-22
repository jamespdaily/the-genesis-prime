-- The path mission progress of one character stored together with its path experience, in one
-- statement: the character `$1` of the account `$2` gets the rows whose mission ids are `$4`,
-- completed flags `$5`, first words `$6` and second words `$7` (four lists of one length, entry i
-- being the i-th of each), and the experience totals `$8` (Soldier), `$9` (Settler), `$10`
-- (Scientist) and `$11` (Explorer). It changes only while the character is still held by the
-- login that asks, that is while its `session_epoch` ($3) is still the one that login was told
-- (load_character.sql). A row replaces the row of its mission whole, and a row or a total that
-- already holds its values is left as it is, so a retry stores nothing the second time. A
-- refusing check of a table (character_path_mission_id_in_range,
-- character_path_mission_objective_word_in_range, character_path_mission_state_word_in_range,
-- or a path experience check of character) raises, which rolls the whole transaction back: the
-- rows and the totals are stored together or not at all.
-- The row it returns says how many characters the statement found (`held`, 0 or 1) and how
-- many rows it stored (`stored`, the mission rows and the character's row): held 0 is a
-- character another login holds, held 1 and stored 0 values the database already holds.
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
  insert into character_path_mission as held
    (character_id, path_mission_id, completed, objective_word, state_word)
  select allowed.character_id, mission.path_mission_id, mission.completed,
    mission.objective_word, mission.state_word
  from allowed,
    unnest($4::int[], $5::boolean[], $6::bigint[], $7::bigint[])
      as mission (path_mission_id, completed, objective_word, state_word)
  on conflict (character_id, path_mission_id) do update
    set completed = excluded.completed,
        objective_word = excluded.objective_word,
        state_word = excluded.state_word
    where (held.completed, held.objective_word, held.state_word)
      is distinct from (excluded.completed, excluded.objective_word, excluded.state_word)
  returning 1
),
totalled as (
  update character
  set soldier_experience = $8::bigint,
      settler_experience = $9::bigint,
      scientist_experience = $10::bigint,
      explorer_experience = $11::bigint
  from allowed
  where character.character_id = allowed.character_id
    and (character.soldier_experience, character.settler_experience,
         character.scientist_experience, character.explorer_experience)
      is distinct from ($8::bigint, $9::bigint, $10::bigint, $11::bigint)
  returning 1
)
select
  (select count(*) from allowed)::int as held,
  ((select count(*) from written) + (select count(*) from totalled))::int as stored;
